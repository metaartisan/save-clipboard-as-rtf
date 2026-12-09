# SaveClipNote

**See it. Select it. Copy it. Hotkey to save.**

Save a clip to a file without switching apps. On first launch, click **Select Folder**, pick a destination, then click **Use This Folder** to grant access. Copy something and press the default hotkey **⌃⌥⌘S**. Text saves as RTF, clips with images save as RTFD, and the first nonblank line supplies the filename.
Press **Space** in Finder to preview the clip and sort it later. A shared prefix groups clips by date, site, or project when you sort by Name. A postfix adds context after the copied words.

![SaveClipNote Settings showing the hotkey and destination folder](SaveClipNote.site/assets/hotkey-folder.png)

| Save from | What happens |
| --- | --- |
| **⌃⌥⌘S** or the icon in Settings | Saves the clipboard as RTF or RTFD in your chosen folder. |
| **Dock menu** or optional **menu bar** | Offers SaveClipNote, Markdown, and plain text. Markdown keeps basic bold, italic, and links when present. |
| **Drop a selection onto the app icon** | Saves the dropped content as RTF or RTFD in your chosen folder. |

Drop a folder onto **Save to** when you want to collect clips somewhere else. Use **Watch & Notify** where a new-file signal would help. Start with one folder, then drop another into **Folders to watch** and confirm to add it. Watchers run while the app is open.

[Read the manual](MANUAL.md) · [Code license](LICENSE) · [Support](mailto:SaveClipNote.support@metatheory.com)

SaveClipNote is free and open source. The code is available under either the [MIT License](LICENSE-MIT) or the [Apache License 2.0](LICENSE-APACHE), at your option. The $0.99 Mac App Store edition is in review.

## Build from source

The app targets macOS 14 or later. Install Xcode and XcodeGen, then run:

~~~sh
./script/build_and_run.sh
~~~

Use `./script/build_and_run.sh --build-only` to build without launching.
