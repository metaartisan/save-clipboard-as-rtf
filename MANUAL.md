# SaveClipNotes manual

**Save the clip. Keep going. The file is yours.**

Use the hotkey to save to the Desktop while you’re still in the app you copied from. Use Finder’s Quick Action when you already know where the clip belongs.

## Install

The supplied workflow helpers target Apple silicon. They have been tested on macOS 27. The current build is unsigned for distribution and has yet to be notarized.

1. [Download the current workflows](https://github.com/metaartisan/save-clipboard-as-rtf/archive/refs/heads/main.zip) and unzip the download. In Finder, choose **Go → Go to Folder** and enter `~/Library/Services`. Create the Services folder if needed.
2. Copy **ClipNotes.workflow** into Services for the Finder action. For shortcuts, also copy **Save Clipboard as RTF.workflow** for Desktop and **Save Clipboard as RTF to Downloads.workflow** for Downloads. Keep the workflow names as supplied.
3. In Finder, Control-click a file or folder and look under **Quick Actions**. If ClipNotes is hidden, choose **Customize** and enable it.
4. To assign a shortcut, open **System Settings → Keyboard → Keyboard Shortcuts → Services**. Assign **⌃⌥⌘S** to **Save Clipboard as RTF** if you want the Desktop shortcut. Give the Downloads action a different shortcut if you use both.

## Save to a Finder selection

1. Copy the text or image you want to keep.
2. In Finder, select one folder to save inside it, or one file to save beside it.
3. Control-click the selection and choose **Quick Actions → ClipNotes**.
4. The **ClipNote** dialog shows what’s on the clipboard, the destination, and the available formats.

| Clipboard contents | Available formats |
| --- | --- |
| Plain text | Markdown (.md), TXT, RTF |
| Formatted text | RTF, Markdown, TXT |
| Image or text with an image | RTFD |

## Save straight to the Desktop

**Select → copy → ⌃⌥⌘S → keep reading.** The Desktop action chooses Markdown for plain text, RTF for formatted text, and RTFD for images. A Markdown capture contains the original clipboard text. The Desktop action also tries to add a line count as a Finder comment for text captures. The Downloads action saves copied text as RTF.

RTF makes dark backgrounds white, raises small text to an 18-point minimum, and retains supported links supplied by the copying app. Include any source link you want to keep when you copy.

## Clipboard privacy

SaveClipNotes reads the clipboard when you invoke a save. It keeps no clipboard history. The macOS importer can load referenced resources when it processes copied HTML.

## Find and remove captures

Text notes take their name from the first nonblank line. An image-only capture uses a name like `Untitled.26.12.03.08.37.50.rtfd`. Duplicate names get a numbered suffix. Sort by **Date Added** in Finder to see the latest captures together.

Select a capture in Finder and press **Space** to try Quick Look. Finder’s Paste command can create a `.textClipping` whose preview shows only an icon and file details. Use the hotkey or the ClipNotes Quick Action to save a document you can open in a text editor. TextEdit opens both `.rtf` and `.rtfd`. [Apple’s Quick Look guide](https://support.apple.com/guide/mac-help/mh14119/mac)

To uninstall, move the installed ClipNotes workflows from `~/Library/Services` to the Trash and remove any shortcuts you assigned.
