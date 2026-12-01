-- Personal Combat Text
--
-- Moves Blizzard's own floating combat text (the text about you: damage and
-- healing taken, misses, reputation, honor, "+Combat", auras...) to a place
-- you choose. Blizzard still creates, colours, fades and releases every
-- message; this addon only decides where each string is drawn.
-- Floating numbers above enemies are a different system and are not touched.
--
-- Why the addon computes the motion itself (12.x / WoW Forever):
--   * A string that shows a secret combat value has secret anchors: GetPoint()
--     returns secrets, and the x, y Blizzard computes each frame for it are
--     secret too. Addon code may not do arithmetic on secrets, and a secret
--     offset handed to SetPoint by addon code ends up ignored (the text froze).
--   * So for every message the addon replays Blizzard's own animation
--     (same scroll / arc / sticky crit, same stacking rules, same timing)
--     with plain numbers it owns, from the message's start time, and anchors
--     the string itself, shifted by the saved offset.
--   * Blizzard's handlers are never replaced, only post-hooked with
--     hooksecurefunc, so Blizzard code keeps running untainted. Nothing here
--     reads the combat log or the displayed text.

local ADDON_NAME, ns = ... -- ns: shared with Options.lua (ns.API, ns.COMMANDS)

local DEFAULTS = { x = 0, y = 0, scale = 1 }
local MIN_SCALE, MAX_SCALE = 0.3, 2

-- Blizzard values (Blizzard_CombatText, CombatTextConstants / CombatTextMixin).
local SCROLL_TIME = 1.9        -- MessageScrollSpeed: seconds a message lives
local FOUNTAIN_RADIUS = 150    -- FountainScroll radius
local STAGGER_RANGE = 20       -- horizontal jitter for staggered messages
local LINE_GAP = 16            -- added to textSpacing between stacked messages
local CRIT_GAP = 30            -- crit lines are taller

local db
local installed = false
local hookedStrings = setmetatable({}, { __mode = "k" })
local hookedCount = 0
local applying = false -- guards against re-entering our own SetPoint
local mover

-- Per string: the message it currently shows, in plain numbers we own.
-- { t0 = start time, x0, y0 = start point, sticky, fountain, xDir }
local motion = setmetatable({}, { __mode = "k" })
local nextXDir = 1      -- fountain messages alternate left / right
local adjustSign = 1    -- overflowing stacks alternate sides, like Blizzard

local stats = {
    installMode = "none", addMessageCalls = 0, onUpdateCalls = 0,
    positioned = 0, applyErrors = 0, lastError = nil,
}
local errorShown = false

local function Print(msg)
    print("|cff66ccffPersonalCombatText|r: " .. msg)
end

local function IsAddOnLoadedCompat(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        return C_AddOns.IsAddOnLoaded(name)
    end
    return IsAddOnLoaded and IsAddOnLoaded(name)
end

local function IsSecret(v)
    return issecretvalue and issecretvalue(v) or false
end

local function IsPlainNumber(v)
    return type(v) == "number" and not IsSecret(v)
end

local function Count(key)
    stats[key] = (stats[key] or 0) + 1
end

local function ReadCVar(name)
    local getter = (C_CVar and C_CVar.GetCVar) or GetCVar
    local ok, value = pcall(getter, name)
    if ok then return value end
end

---------------------------------------------------------------------------
-- Layout: Blizzard's start / end points and spacing, as plain numbers
---------------------------------------------------------------------------

-- The list of strings currently animating: CombatText.activeFontStrings in the
-- mixin version (12.x / Forever), COMBAT_TEXT_TO_ANIMATE in older clients.
local function ActiveList()
    return (CombatText and CombatText.activeFontStrings) or COMBAT_TEXT_TO_ANIMATE
end

local function FloatMode()
    return ReadCVar("floatingCombatTextFloatMode_v2") or ReadCVar("floatingCombatTextFloatMode") or "1"
end

-- Start / end points, recomputed like CombatTextMixin:UpdateDisplayedMessages.
-- Blizzard's own table is used when its numbers are plain.
-- Cached for the current frame: GetTime() does not change within a frame.
local layoutCache, layoutTime
local function Layout()
    local now = GetTime()
    if layoutCache and layoutTime == now then return layoutCache end
    local scaleY = WorldFrame:GetHeight() / 768
    local scaleX = WorldFrame:GetWidth() / 1024
    local L = {
        spacing = 10 * scaleY,
        offsetMax = 130 * scaleY,
        offsetAdjust = 80 * scaleX,
        startX = 0, endX = 0,
        startY = 384 * scaleY,
        endY = (FloatMode() == "2") and (159 * scaleY) or (609 * scaleY),
    }
    local loc = (CombatText and CombatText.textLocations) or COMBAT_TEXT_LOCATIONS
    if loc then
        for _, k in ipairs({ "startX", "startY", "endX", "endY" }) do
            if IsPlainNumber(loc[k]) then L[k] = loc[k] end
        end
    end
    layoutCache, layoutTime = L, now
    return L
end

-- Where a message is, t seconds after it started (Blizzard's scroll functions).
local function PositionAt(m, L, t)
    if t > SCROLL_TIME then t = SCROLL_TIME end
    if m.sticky then
        return m.x0, m.y0
    end
    local p = t / SCROLL_TIME
    if m.fountain then
        local a = p * math.pi / 2
        return m.x0 - m.xDir * (FOUNTAIN_RADIUS * (1 - math.cos(a))),
               m.y0 + FOUNTAIN_RADIUS * math.sin(a)
    end
    return m.x0 + (L.endX - L.startX) * p,
           m.y0 + (L.endY - L.startY) * p
end

---------------------------------------------------------------------------
-- Placing strings
---------------------------------------------------------------------------

local function DoPlace(fs)
    local m = motion[fs]
    if not m then
        -- A string already on screen when we started: animate it from now.
        local L = Layout()
        m = { t0 = GetTime(), x0 = L.startX, y0 = L.startY, xDir = 1 }
        motion[fs] = m
    end
    local x, y = PositionAt(m, Layout(), GetTime() - m.t0)
    -- The text size is a scale on the string; anchor offsets are expressed in
    -- the string's own (scaled) units, so divide them to keep the same spot.
    local s = db.scale
    if fs.SetScale then
        fs:SetScale(s)
    else
        s = 1
        stats.noSetScale = true
    end
    fs:SetPoint("TOP", WorldFrame, "BOTTOM", (x + db.x) / s, (y + db.y) / s)
    stats.positioned = stats.positioned + 1
end

local function IsDefaultSetup()
    return db.x == 0 and db.y == 0 and db.scale == 1
end

-- Anchor a string where our replay of Blizzard's animation puts it, shifted.
-- With no offset and no size change, Blizzard's own placement is left alone.
local function Place(fs)
    if applying then return end
    if IsDefaultSetup() then return end
    applying = true
    local ok, err = pcall(DoPlace, fs)
    applying = false
    if not ok then
        stats.applyErrors = stats.applyErrors + 1
        stats.lastError = tostring(err)
        if not errorShown then
            errorShown = true
            Print("error while moving the text: " .. tostring(err))
        end
    end
end

local function HookString(fs)
    if not fs or hookedStrings[fs] then return end
    if not (fs.GetObjectType and fs:GetObjectType() == "FontString") then return end
    hookedStrings[fs] = true
    hookedCount = hookedCount + 1
    stats.hookedStrings = hookedCount
    -- Blizzard re-anchors each animating string every frame; ours comes right after.
    hooksecurefunc(fs, "SetPoint", Place)
end

local function HookAllStrings()
    for _, region in ipairs({ CombatText:GetRegions() }) do
        HookString(region)
    end
end

-- A new message: pick its start point with Blizzard's stacking rules, so
-- messages arriving together do not overlap.
local function StartMotion(fs, scrollFunction, displayType, isStaggered)
    local L = Layout()
    local now = GetTime()

    local sticky = displayType == "crit" or displayType == "sticky"
    local fountain = false
    if not sticky then
        local util = CombatTextUtil
        if util and util.FountainScroll and scrollFunction ~= nil and not IsSecret(scrollFunction) then
            fountain = scrollFunction == util.FountainScroll
        else
            fountain = FloatMode() == "3"
        end
    end
    local up = fountain or L.startY < L.endY
    local gap = (L.spacing + (sticky and CRIT_GAP or LINE_GAP)) * db.scale

    -- Stack against the messages still on screen.
    local y0 = L.startY
    local list = ActiveList()
    if list then
        for _, other in ipairs(list) do
            local m = motion[other]
            if other ~= fs and m and (now - m.t0) < SCROLL_TIME then
                local _, oy = PositionAt(m, L, now - m.t0)
                if up then
                    if oy - gap < y0 then y0 = oy - gap end
                else
                    if oy + gap > y0 then y0 = oy + gap end
                end
            end
        end
    end

    local x0 = L.startX
    if math.abs(y0 - L.startY) > L.offsetMax then
        -- Stack too tall: restart at the start point, on alternating sides.
        y0 = L.startY
        adjustSign = -adjustSign
        x0 = x0 + adjustSign * L.offsetAdjust
    end
    if isStaggered == true then
        x0 = x0 + math.random(0, STAGGER_RANGE) - STAGGER_RANGE / 2
    end

    nextXDir = -nextXDir
    motion[fs] = { t0 = now, x0 = x0, y0 = y0, sticky = sticky, fountain = fountain, xDir = nextXDir }
end

-- Post-hook of AddMessage(message, scrollFunction, r, g, b, displayType, isStaggered):
-- the new string is the last active one.
local function OnMessageAdded(_, _, scrollFunction, _, _, _, displayType, isStaggered)
    stats.addMessageCalls = stats.addMessageCalls + 1
    local list = ActiveList()
    local fs = list and list[#list]
    if not fs then
        HookAllStrings()
        return
    end
    HookString(fs)
    if IsSecret(displayType) then displayType = nil end
    if IsSecret(isStaggered) then isStaggered = nil end
    local ok, err = pcall(StartMotion, fs, scrollFunction, displayType, isStaggered)
    if not ok then
        stats.applyErrors = stats.applyErrors + 1
        stats.lastError = tostring(err)
        motion[fs] = nil
    end
    Place(fs)
end

local function Install()
    if installed then return end
    if type(CombatText) ~= "table" then return end

    if type(CombatText.AddMessage) == "function" then
        -- Mixin version (12.x / Forever): CombatTextMixin:AddMessage.
        hooksecurefunc(CombatText, "AddMessage", OnMessageAdded)
        stats.installMode = "mixin"
    elseif type(CombatText_AddMessage) == "function" then
        -- Older clients: global function (no self argument).
        hooksecurefunc("CombatText_AddMessage", function(...) OnMessageAdded(nil, ...) end)
        stats.installMode = "global"
    else
        stats.installMode = "onupdate-only"
    end
    installed = true
    HookAllStrings()

    -- Safety net, whatever path Blizzard uses to add messages: hook any active
    -- string not seen yet; from the next frame on its SetPoint hook places it.
    CombatText:HookScript("OnUpdate", function()
        stats.onUpdateCalls = stats.onUpdateCalls + 1
        local list = ActiveList()
        if not list then return end
        for _, fs in ipairs(list) do
            if not hookedStrings[fs] then
                HookString(fs)
            end
        end
    end)
end

---------------------------------------------------------------------------
-- Diagnostics: /pct debug stores a snapshot in the saved variables, read
-- outside the game after /reload. Live counters are saved as db.stats.
---------------------------------------------------------------------------

local seenEvents = { count = 0, types = {} }

local probe = CreateFrame("Frame")
pcall(probe.RegisterEvent, probe, "COMBAT_TEXT_UPDATE")
probe:SetScript("OnEvent", function(_, _, messageType)
    seenEvents.count = seenEvents.count + 1
    local key = "<nil>"
    if messageType ~= nil then
        key = IsSecret(messageType) and "<secret>" or tostring(messageType)
    end
    seenEvents.types[key] = (seenEvents.types[key] or 0) + 1
end)

local function CollectDebug()
    local d = {}
    d.time = date("%Y-%m-%d %H:%M:%S")
    d.build = { GetBuildInfo() }
    for i, v in ipairs(d.build) do d.build[i] = tostring(v) end
    d.combatTextLoaded = tostring(IsAddOnLoadedCompat("Blizzard_CombatText"))
    d.events = { count = seenEvents.count, types = seenEvents.types }
    d.floatMode = tostring(FloatMode())

    local L = Layout()
    d.layout = ("start %.1f,%.1f end %.1f,%.1f spacing %.1f max %.1f"):format(
        L.startX, L.startY, L.endX, L.endY, L.spacing, L.offsetMax)

    local list = ActiveList()
    d.active = {}
    if list then
        local now = GetTime()
        for i, fs in ipairs(list) do
            local m = motion[fs]
            d.active[i] = m and ("t=%.2f x0=%.1f y0=%.1f sticky=%s fountain=%s"):format(
                now - m.t0, m.x0, m.y0, tostring(m.sticky), tostring(m.fountain)) or "no motion"
        end
    end
    db.debug = d
end

---------------------------------------------------------------------------
-- Mover box (drag to place). Its top edge is where messages start.
---------------------------------------------------------------------------

local function TextScale()
    return (CombatText and CombatText:GetEffectiveScale()) or UIParent:GetEffectiveScale()
end

local function PlaceMover()
    local s, u = TextScale(), mover:GetEffectiveScale()
    local L = Layout()
    mover:ClearAllPoints()
    mover:SetPoint("TOP", WorldFrame, "BOTTOM", (L.startX + db.x) * s / u, (L.startY + db.y) * s / u)
end

local function SaveMoverPosition()
    local s, u = TextScale(), mover:GetEffectiveScale()
    local w = WorldFrame:GetEffectiveScale()
    local L = Layout()
    local cx = mover:GetCenter() * u
    local top = mover:GetTop() * u
    local wfCx = WorldFrame:GetCenter() * w
    local wfBottom = WorldFrame:GetBottom() * w
    db.x = math.floor((cx - wfCx) / s - L.startX + 0.5)
    db.y = math.floor((top - wfBottom) / s - L.startY + 0.5)
    PlaceMover()
end

local function CreateMover()
    mover = CreateFrame("Frame", "PersonalCombatTextAnchor", UIParent, "BackdropTemplate")
    mover:SetSize(160, 28)
    mover:SetFrameStrata("DIALOG")
    mover:SetMovable(true)
    mover:SetClampedToScreen(true)
    mover:EnableMouse(true)
    mover:RegisterForDrag("LeftButton")
    if mover.SetBackdrop then
        mover:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        mover:SetBackdropColor(0.1, 0.4, 0.8, 0.35)
        mover:SetBackdropBorderColor(0.4, 0.8, 1, 0.9)
    end
    local label = mover:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("CENTER")
    label:SetText("Personal combat text")
    mover:SetScript("OnDragStart", function(self) self:StartMoving() end)
    mover:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveMoverPosition()
        Print(("position: %d, %d"):format(db.x, db.y))
        if ns.OnSettingsChanged then ns.OnSettingsChanged() end
    end)
    mover:Hide()
end

---------------------------------------------------------------------------
-- Settings API, shared by the slash commands and the options panel
---------------------------------------------------------------------------

local API = {}
ns.API = API

-- Called whenever a value changes; the options panel sets it to refresh itself.
local function Changed()
    if ns.OnSettingsChanged then ns.OnSettingsChanged() end
end

-- Errors from the options panel: shown once in the chat, kept in db.stats.
function API.ReportError(where, err)
    stats.uiError = where .. ": " .. tostring(err)
    if not stats.uiErrorShown then
        stats.uiErrorShown = true
        Print("error in " .. where .. ": " .. tostring(err):match("^[^\n]*"))
    end
end

function API.GetOffset() return db.x, db.y end
function API.GetScale() return db.scale end
function API.GetScaleRange() return MIN_SCALE, MAX_SCALE end
function API.IsInstalled() return installed end
function API.IsUnlocked() return mover ~= nil and mover:IsShown() end

-- Rough slider ranges for the offset: the whole screen around the start point.
function API.GetOffsetRange()
    local L = Layout()
    local w, h = WorldFrame:GetWidth(), WorldFrame:GetHeight()
    return math.floor(-w / 2 - L.startX), math.ceil(w / 2 - L.startX),
           math.floor(-L.startY), math.ceil(h - L.startY)
end

-- Strings keep the scale we gave them; put them back to Blizzard's size when
-- the addon stops placing them.
local function ResetStringScales()
    if not IsDefaultSetup() then return end
    for fs in pairs(hookedStrings) do
        pcall(fs.SetScale, fs, 1)
    end
end

function API.SetOffset(x, y)
    db.x, db.y = math.floor(x + 0.5), math.floor(y + 0.5)
    ResetStringScales()
    if mover:IsShown() then PlaceMover() end
    Changed()
end

function API.SetScale(s)
    db.scale = math.max(MIN_SCALE, math.min(MAX_SCALE, s))
    ResetStringScales()
    Changed()
end

function API.ResetPosition()
    API.SetOffset(0, 0)
end

function API.SetUnlocked(unlocked)
    if unlocked then
        if not installed then
            Print("Blizzard's floating combat text is not loaded: turn it on in Options > Combat.")
        end
        PlaceMover()
        mover:Show()
    else
        mover:Hide()
    end
    Changed()
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

-- Listed by /pct help and in the options panel.
ns.COMMANDS = {
    { "/pct", "Open this options panel." },
    { "/pct unlock", "Show the blue frame. Drag it with the left mouse button: its top edge is where messages start." },
    { "/pct lock", "Hide the blue frame. The position is kept." },
    { "/pct X Y", "Set the exact offset from Blizzard's default start point, e.g. /pct 300 -150 (right 300, down 150)." },
    { "/pct size N", ("Text size, from %.1f to %.1f. 1 is Blizzard's size, e.g. /pct size 0.7."):format(MIN_SCALE, MAX_SCALE) },
    { "/pct reset", "Back to Blizzard's default position (the size is kept)." },
    { "/pct status", "Quick status: hooks, offset, size, errors." },
    { "/pct debug", "Save a full diagnostic in the saved variables (then /reload)." },
    { "/pct help", "List these commands in the chat." },
}

local function Help()
    for _, c in ipairs(ns.COMMANDS) do
        Print(c[1] .. " - " .. c[2])
    end
end

SLASH_PERSONALCOMBATTEXT1 = "/pct"
SlashCmdList.PERSONALCOMBATTEXT = function(msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local x, y = msg:match("^(%-?%d+)%s+(%-?%d+)$")
    local size = msg:match("^size%s+([%d%.,]+)$")
    if msg == "" or msg == "options" or msg == "config" then
        if ns.OpenOptions and ns.OpenOptions() then return end
        Help()
    elseif size then
        local s = tonumber((size:gsub(",", ".")))
        if not s then
            Print("invalid size. Example: /pct size 0.7")
            return
        end
        API.SetScale(s)
        Print(("text size: %.2f"):format(db.scale))
    elseif x then
        API.SetOffset(tonumber(x), tonumber(y))
        Print(("position: %d, %d"):format(db.x, db.y))
    elseif msg == "unlock" then
        API.SetUnlocked(true)
    elseif msg == "lock" then
        API.SetUnlocked(false)
    elseif msg == "reset" then
        API.ResetPosition()
        Print("default position restored.")
    elseif msg == "debug" then
        CollectDebug()
        Print("diagnostic saved. Type /reload to write it to disk.")
    elseif msg == "status" then
        Print(("Blizzard_CombatText loaded: %s, hooks: %s (%s), tracked texts: %d"):format(
            tostring(IsAddOnLoadedCompat("Blizzard_CombatText")), tostring(installed),
            stats.installMode, hookedCount))
        Print(("offset: %d, %d, size: %.2f, placements: %d, errors: %d"):format(
            db.x, db.y, db.scale, stats.positioned, stats.applyErrors))
    else
        Help()
    end
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, _, name)
    if name == ADDON_NAME then
        PersonalCombatTextDB = PersonalCombatTextDB or {}
        db = PersonalCombatTextDB
        for k, v in pairs(DEFAULTS) do
            if db[k] == nil then db[k] = v end
        end
        -- Version 1 measured offsets from a wrong origin on the 12.x combat text: start over.
        if db.version ~= 2 then
            db.x, db.y = 0, 0
            db.version = 2
        end
        db.debug = nil -- old snapshots; /pct debug writes a new one
        -- Live counters, saved on every /reload or logout without any command.
        stats.session = date("%Y-%m-%d %H:%M:%S")
        db.stats = stats
        CreateMover()
        if IsAddOnLoadedCompat("Blizzard_CombatText") then
            Install()
        end
    elseif name == "Blizzard_CombatText" then
        Install()
    end
end)
