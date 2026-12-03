# SaveClipNotes

**Save the clip. Keep going. The file is yours.**

Copy text or an image, then hit the hotkey. SaveClipNotes puts a file on your Desktop that you can open, move, or rename whenever you like.

| Where you start | What happens |
| --- | --- |
| **⌃⌥⌘S** after copying | Saves straight to the Desktop. Plain text becomes `.md`, formatted text becomes `.rtf`, and images become `.rtfd`. |
| **Finder → Quick Actions → ClipNotes** | Opens the **ClipNote** dialog with the destination and the formats available for this clip. |

Text clips get their filename from the first nonblank line. Image-only clips get a timestamped name, such as `Untitled.26.12.03.08.37.50.rtfd`. The separate Downloads shortcut saves text as RTF.

[Download the current workflows](https://github.com/metaartisan/save-clipboard-as-rtf/archive/refs/heads/main.zip) · [Read the manual](MANUAL.md)

## Build from source

Run `./ClipNotes.ai.build/build.sh` from the project root with Apple's command-line developer tools. The script builds and self-tests all three helpers for the current Mac. The existing bundled helpers are Apple silicon builds.

The Finder action's Swift entry point is in `ClipNotes.workflow/Contents/Resources/main.swift`. The two shortcut workflows retain their helpers' source in `Contents/Resources/SaveClipboard.swift`.
