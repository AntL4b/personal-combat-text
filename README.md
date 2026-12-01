<p align="center">
  <img src="media/pct-icon-big-w-text.webp" alt="Personal Combat Text" width="200">
</p>

# Personal Combat Text

Blizzard shows the damage, healing and other combat messages about **you** right under your character. That is often where you want your raid frames, nameplates or WeakAuras, and the text ends up covering them.

**Personal Combat Text** moves all of that floating text to the spot you choose, and lets you resize it. Everything else stays Blizzard's: same messages, same colors, same animations.

## Screenshots

Combat text moved away from the character, at a smaller size:

![Combat text moved away from the character](media/gallery-1.png)

The placement frame, shown with `/pct unlock`. Drag it to choose where messages start:

![The placement frame](media/gallery-2.png)

The options panel:

![The options panel](media/gallery-3.png)

## Features

- **Moves all of your personal floating combat text**: incoming damage and healing, dodges, parries, misses, aura gains and fades, entering and leaving combat, reputation, and so on.
- **Keeps Blizzard's animations**: messages still scroll up, scroll down or arc, following your *Float Mode* setting. Crits still pop in place, and messages still stack the way Blizzard stacks them.
- **Adjustable text size**: from 0.3x to 2x Blizzard's size.
- **Drag-and-drop placement**: unlock a frame, drag it where you want the text to start, then lock it again.
- **Options panel** in *Options > AddOns > Personal Combat Text*:
  - sliders for the horizontal offset, the vertical offset and the text size;
  - **- / +** buttons for fine tuning (hold **Shift** for steps of 10);
  - input boxes to type an exact value;
  - reset buttons for the position and the size;
  - the full list of chat commands.
- **Lightweight and safe**: the addon never replaces Blizzard code, it only adds hooks. With the default settings it changes nothing at all.
- **Built for the Midnight API (12.x)**: works with the new protected combat values and does not cause taint errors.
- Settings are saved account-wide.

## Chat commands

| Command | Description |
|---|---|
| `/pct` | Open the options panel. |
| `/pct unlock` | Show the placement frame. Drag it with the left mouse button: its top edge is where messages start. |
| `/pct lock` | Hide the placement frame. The position is kept. |
| `/pct X Y` | Set an exact offset from Blizzard's default start point, e.g. `/pct 300 -150` (300 to the right, 150 down). |
| `/pct size N` | Set the text size, from 0.3 to 2 (1 is Blizzard's size), e.g. `/pct size 0.7`. |
| `/pct reset` | Go back to Blizzard's default position (the size is kept). |
| `/pct status` | Show a quick status: hooks, offset, size, errors. |
| `/pct debug` | Save a full diagnostic to the saved variables (then `/reload`). |
| `/pct help` | List the commands in the chat. |

## Requirements

Blizzard's floating combat text must be turned on: *Options > Combat > Scrolling Combat Text for Self*. This addon moves that text; it does not create its own.

## Compatibility

- WoW Forever (Interface 16001)
- Retail / Midnight 12.x

## Feedback

Found a bug or have an idea? Leave a comment or open an issue. Including the output of `/pct status` helps a lot.

## License

Released under the [MIT License](LICENSE).
