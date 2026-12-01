-- Personal Combat Text: options panel (Game Menu > Options > AddOns).
--
-- Everything goes through ns.API from PersonalCombatText.lua, the same
-- functions the slash commands use, so the panel, the commands and the
-- draggable frame always show the same values.

local _, ns = ...

local PANEL_NAME = "Personal Combat Text"
local CONTENT_WIDTH = 580

local panel = CreateFrame("Frame")
panel.name = PANEL_NAME
panel:Hide()

-- Scrollable content: the command list makes the page taller than the
-- options area on small screens.
local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 0, -6)
scroll:SetPoint("BOTTOMRIGHT", -28, 6)
local content = CreateFrame("Frame", nil, scroll)
content:SetSize(CONTENT_WIDTH, 800)
scroll:SetScrollChild(content)

local rows = {}          -- slider rows, refreshed together
local refreshers = {}    -- other widgets to refresh

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------

local function Header(text, y)
    local fs = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    fs:SetPoint("TOPLEFT", 16, y)
    fs:SetText(text)
    return fs
end

local function Paragraph(text, y, template)
    local fs = content:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
    fs:SetPoint("TOPLEFT", 16, y)
    fs:SetWidth(CONTENT_WIDTH - 32)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs, fs:GetStringHeight()
end

-- A labelled slider with an edit box for an exact value.
-- getValue() returns the current value; getRange() its min and max;
-- commit(v) applies a new value through the API.
local Button -- defined below, used by the - / + buttons

local function SliderRow(label, y, step, fmt, getValue, getRange, commit)
    local row = CreateFrame("Frame", nil, content)
    row:SetSize(CONTENT_WIDTH - 32, 56)
    row:SetPoint("TOPLEFT", 16, y)

    local title = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    title:SetPoint("TOPLEFT", 0, 0)
    title:SetText(label)

    -- Drawn with plain colour textures: no Blizzard template or art file, which
    -- may be missing or different on this client.
    local slider = CreateFrame("Slider", nil, row)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(320, 18)
    slider:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    slider:SetHitRectInsets(0, 0, -6, -6)

    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(0.25, 0.25, 0.25, 0.9)
    track:SetPoint("LEFT", 0, 0)
    track:SetPoint("RIGHT", 0, 0)
    track:SetHeight(6)

    local thumb = slider:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(1, 0.82, 0, 1)
    thumb:SetSize(10, 18)
    slider:SetThumbTexture(thumb)

    slider:SetValueStep(step)
    if slider.SetObeyStepDrag then slider:SetObeyStepDrag(true) end
    slider:EnableMouseWheel(true)

    local low = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    low:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -2)
    local high = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    high:SetPoint("TOPRIGHT", slider, "BOTTOMRIGHT", 0, -2)

    -- - / + buttons: one step per click, ten steps with Shift held.
    local function Nudge(direction)
        local n = IsShiftKeyDown() and 10 or 1
        local v = getValue() + direction * n * step
        v = math.floor(v / step + 0.5) * step -- no float drift on 0.05 steps
        commit(v)
        row.Refresh()
    end
    local minus = Button("-", 24, function() Nudge(-1) end, row)
    minus:SetPoint("LEFT", slider, "RIGHT", 16, 0)

    local box = CreateFrame("EditBox", nil, row, "BackdropTemplate")
    box:SetSize(70, 22)
    box:SetPoint("LEFT", minus, "RIGHT", 6, 0)
    box:SetFontObject(GameFontHighlight)
    box:SetTextInsets(6, 6, 0, 0)
    box:SetAutoFocus(false)
    box:SetJustifyH("CENTER")
    if box.SetBackdrop then
        box:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        box:SetBackdropColor(0, 0, 0, 0.6)
        box:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
    end

    local plus = Button("+", 24, function() Nudge(1) end, row)
    plus:SetPoint("LEFT", box, "RIGHT", 6, 0)

    local updating = false

    function row.Refresh()
        local v = getValue()
        local minV, maxV = getRange()
        updating = true
        slider:SetMinMaxValues(minV, maxV)
        slider:SetValue(math.max(minV, math.min(maxV, v)))
        updating = false
        low:SetText(fmt:format(minV))
        high:SetText(fmt:format(maxV))
        if not box:HasFocus() then
            box:SetText(fmt:format(v))
        end
    end

    slider:SetScript("OnValueChanged", function(_, value)
        if updating then return end
        commit(value)
    end)
    slider:SetScript("OnMouseWheel", function(self, delta)
        self:SetValue(self:GetValue() + delta * step)
    end)

    box:SetScript("OnEnterPressed", function(self)
        local v = tonumber((self:GetText():gsub(",", ".")))
        self:ClearFocus()
        if v then commit(v) end
        row.Refresh()
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        row.Refresh()
    end)
    box:SetScript("OnEditFocusLost", function()
        row.Refresh()
    end)

    rows[#rows + 1] = row
    return row
end

-- Blizzard's standard button; a plain drawn one if the template is missing.
-- parent defaults to the page content.
function Button(text, width, onClick, parent)
    parent = parent or content
    local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
    if not ok or not b then
        b = CreateFrame("Button", nil, parent, "BackdropTemplate")
        if b.SetBackdrop then
            b:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Buttons\\WHITE8X8",
                edgeSize = 1,
            })
            b:SetBackdropColor(0.35, 0.05, 0.05, 0.9)
            b:SetBackdropBorderColor(0.7, 0.6, 0.2, 1)
        end
        local label = b:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        label:SetPoint("CENTER")
        b:SetFontString(label)
    end
    b:SetSize(width, 24)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------

local function Build()
    local API = ns.API
    local y = -8

    local title = content:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, y)
    title:SetText(PANEL_NAME)
    y = y - 32

    local _, h = Paragraph("Moves Blizzard's floating combat text about you (damage and healing taken, misses, "
        .. "auras, entering and leaving combat...) to a place you choose, and sets its size. "
        .. "Blizzard still draws every message: same colours, animation and options.", y)
    y = y - h - 8

    local status = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    status:SetPoint("TOPLEFT", 16, y)
    status:SetWidth(CONTENT_WIDTH - 32)
    status:SetJustifyH("LEFT")
    refreshers[#refreshers + 1] = function()
        if API.IsInstalled() then
            status:SetText("|cff33ff33Blizzard's floating combat text is hooked.|r")
        else
            status:SetText("|cffff5555Blizzard's floating combat text is not loaded: "
                .. "turn it on in Options > Combat.|r")
        end
    end
    y = y - 26

    -- Position
    Header("Position", y)
    y = y - 24
    _, h = Paragraph("Offset from Blizzard's default start point. Positive X moves right, positive Y moves up. "
        .. "0, 0 is Blizzard's own place. You can also drag the blue frame on screen. "
        .. "Use - and + for fine tuning (hold Shift for 10 steps at a time).",
        y, "GameFontHighlightSmall")
    y = y - h - 12

    SliderRow("Horizontal offset (X)", y, 1, "%d",
        function() return (API.GetOffset()) end,
        function() local x1, x2 = API.GetOffsetRange() return x1, x2 end,
        function(v) local _, oy = API.GetOffset() API.SetOffset(v, oy) end)
    y = y - 62

    SliderRow("Vertical offset (Y)", y, 1, "%d",
        function() local _, oy = API.GetOffset() return oy end,
        function() local _, _, y1, y2 = API.GetOffsetRange() return y1, y2 end,
        function(v) local ox = API.GetOffset() API.SetOffset(ox, v) end)
    y = y - 62

    local unlock = Button("Unlock frame", 150, function()
        API.SetUnlocked(not API.IsUnlocked())
    end)
    unlock:SetPoint("TOPLEFT", 16, y)
    refreshers[#refreshers + 1] = function()
        unlock:SetText(API.IsUnlocked() and "Lock frame" or "Unlock frame")
    end

    local reset = Button("Reset position", 150, function()
        API.ResetPosition()
    end)
    reset:SetPoint("LEFT", unlock, "RIGHT", 10, 0)
    y = y - 40

    -- Size
    Header("Text size", y)
    y = y - 24
    _, h = Paragraph("Scale of the text. 1 is Blizzard's size; critical hits keep their own growth on top of it.",
        y, "GameFontHighlightSmall")
    y = y - h - 12

    SliderRow("Size ratio", y, 0.05, "%.2f",
        function() return API.GetScale() end,
        function() return API.GetScaleRange() end,
        function(v) API.SetScale(v) end)
    y = y - 62

    local resetSize = Button("Reset size", 150, function()
        API.SetScale(1)
    end)
    resetSize:SetPoint("TOPLEFT", 16, y)
    y = y - 40

    -- Commands
    Header("Chat commands", y)
    y = y - 28
    for _, c in ipairs(ns.COMMANDS) do
        local cmd = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        cmd:SetPoint("TOPLEFT", 16, y)
        cmd:SetWidth(120)
        cmd:SetJustifyH("LEFT")
        cmd:SetText(c[1])

        local desc = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        desc:SetPoint("TOPLEFT", 146, y - 1)
        desc:SetWidth(CONTENT_WIDTH - 146 - 16)
        desc:SetJustifyH("LEFT")
        desc:SetText(c[2])

        y = y - math.max(desc:GetStringHeight(), cmd:GetStringHeight()) - 10
    end

    content:SetHeight(-y + 16)
end

local function Refresh()
    for _, row in ipairs(rows) do row.Refresh() end
    for _, fn in ipairs(refreshers) do fn() end
end

-- Errors are hidden in game by default: print them and keep them in the saved
-- variables (db.stats.uiError) so they can be read after /reload.
local function ErrorHandler(err)
    local trace = debugstack and debugstack(2, 6, 0) or ""
    return tostring(err) .. "\n" .. trace
end

local function Run(where, fn)
    local ok, err = xpcall(fn, ErrorHandler)
    if not ok then
        ns.API.ReportError(where, err)
    end
    return ok
end

local built = false
panel:SetScript("OnShow", function()
    if not built then
        built = true
        Run("options build", Build)
    end
    Run("options refresh", Refresh)
end)

-- Values changed elsewhere (slash command, dragged frame): keep the panel in sync.
ns.OnSettingsChanged = function()
    if built and panel:IsVisible() then Run("options refresh", Refresh) end
end

-- "Defaults" button of the options window.
panel.OnDefault = function()
    ns.API.ResetPosition()
    ns.API.SetScale(1)
end

---------------------------------------------------------------------------
-- Registration in the game's AddOns options
---------------------------------------------------------------------------

local category
if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    category = Settings.RegisterCanvasLayoutCategory(panel, PANEL_NAME)
    Settings.RegisterAddOnCategory(category)
elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
end

-- Used by /pct. Returns false when no options window is available.
ns.OpenOptions = function()
    if category and Settings.OpenToCategory then
        Settings.OpenToCategory(category:GetID())
        return true
    elseif InterfaceOptionsFrame_OpenToCategory then
        -- Called twice: the first call only opens the window on old clients.
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
        return true
    end
    return false
end
