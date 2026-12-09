# SaveClipNote manual

**See it. Select it. Copy it. Hotkey to save.**

Most things you copy just need a place where you can find them if you need them later. Save to a file while you’re still in the app you copied from. Use Finder to preview, group, or move your clips when you come back to them.

## Set up the app

1. When SaveClipNote first opens, click **Select Folder**. Select Desktop or another folder, then click **Use This Folder** to grant access. If you cancel the prompt, use **Change Folder…** in Settings when you’re ready.
2. Copy text or an image and press **⌃⌥⌘S**, the default hotkey. Use **Change…** to record a different shortcut.
3. In Finder, select the saved clip and press **Space** for Quick Look. TextEdit opens RTF and RTFD files for editing.

![Hotkey, destination folder, and optional menu bar controls](SaveClipNote.site/assets/hotkey-folder.png)

Start with one destination, such as Desktop. If you want to collect a batch for a project, drop its folder from Finder onto **Save to**, or use the folder picker. That folder stays active until you change it again.

A green checkmark shows when a section is set. Click the header to collapse it. If a shortcut is unavailable, choose a different one or remove its assignment in macOS Services.

## Other ways to save

- **Click the app icon inside Settings.** SaveClipNote saves the clipboard and briefly shows the filename and destination.
- **Control-click the Dock icon.** Choose a save format from the menu.
- **Enable Show SaveClipNote in menu bar.** The clipboard menu starts hidden. Once enabled, it offers the same three formats and a **Quit** command.
- **Drag selected text onto the SaveClipNote app icon.** The app saves the selection delivered by macOS. The source app needs to support dragging a selection.

![The SaveClipNote menu bar menu with default, Markdown, and Text commands](SaveClipNote.site/assets/menu-bar.png)
![The SaveClipNote Dock menu with the same save commands](SaveClipNote.site/assets/dock-menu.png)

| Menu command | File |
| --- | --- |
| **SaveClipNote** | Text becomes `.rtf`. Images and clips with attachments become `.rtfd`. |
| **SaveClipNote as Markdown** | Writes `.md`. Rich text can carry over bold, italic, and links. |
| **SaveClipNote as Text** | Writes plain `.txt`. |

Markdown and Text save only the text portion of a mixed clip. Use the default for images. RTF keeps supported links supplied by the source app and uses a minimum text size of 18 points.

## File naming

Text clips use the first nonblank line of the copied text for the filename. For an image-only clip, expect a timestamped name such as `Untitled.26.12.07.09.41.48.rtfd`. Repeated names get a numbered suffix.

Under **File naming**, turn on **Prefix** or **Postfix**. Choose **Custom**, **Date**, or **Date & Time** from the menu beside each field. Dots separate the filename parts. The preview holds its sample time steady, and the saved name uses the Mac’s local time at capture.

![File naming with a date and time prefix, a ClipNote postfix, and a filename preview](SaveClipNote.site/assets/file-naming.png)

### Give related clips something in common

A shared prefix groups clips when you sort by **Name** in Finder. A postfix keeps the copied words at the front of the filename and adds context at the end.

| What would help you find it? | Example |
| --- | --- |
| **Today’s bucket**. Use a Date prefix to group clips from the same day. A Date & Time postfix shows when you saved each one. | `26.12.08.Meeting notes.rtf` |
| **Source site**. Enter a short site label as a custom prefix or postfix. | `Setup guide.Apple.rtf` |
| **Current project**. Set a project prefix once for a run of related clips. | `Project Atlas.Draft outline.rtf` |

## Watch & Notify

Desktop is selected by default. Start with a folder where a new-file signal would help. For example, watch a project’s export folder if you want to know when another app writes a file there. You can enable Downloads or Documents, or drop a folder onto **Folders to watch** and confirm with **Watch Folder**. Click **Remove** beside an added folder to stop watching it. The app watches for new files at the top level.

Choose a built-in sound or import one. **Beep volume** adjusts the app’s sound independently of system volume. For banners, turn on **Show a notification** and grant macOS notification permission. Watchers run while SaveClipNote is open.

![Watch & Notify with folder access, beep, sound, volume, and banner controls](SaveClipNote.site/assets/watch-notify.png)

## Clipboard privacy

SaveClipNote saves only when you invoke a capture and keeps no clipboard history. Files are written to your chosen folder. Folder watching uses access you grant.

## Support

For assistance, bug reports, or feature requests, email [SaveClipNote.support@metatheory.com](mailto:SaveClipNote.support@metatheory.com). The app’s **Help** menu opens the website, privacy policy, and support page.
