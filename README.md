# Save Clipboard as RTF

Copy text. Press a keyboard shortcut. Keep working.

Two Automator Quick Actions save copied text to Desktop or Downloads without opening an editor or showing a naming dialog. The filename comes from the first nonblank line and is up to about 64 characters including `.rtf`. Long names end at a word break where possible. Duplicate names get a numbered suffix.

Rich text and browser HTML retain supported formatting and links. Text colors are normalized to black on white, and small text is raised to an 18-point minimum. Larger text is preserved. This saves the formatting supplied by the copying app; it does not automatically add attribution or a source URL.

## Requirements

The included helper is for Apple silicon Macs only. Tested on macOS 27. Other macOS versions have not been verified. The helper is not Developer ID signed or notarized. Full Swift source is included inside each workflow under Contents/Resources/SaveClipboard.swift.

## Install

1. Unzip the download.
2. In Finder choose Go > Go to Folder and enter ~/Library/Services (create Services if necessary).
3. Copy either or both .workflow bundles into that folder, keeping their names unchanged.
4. Open System Settings > Keyboard > Keyboard Shortcuts > Services. Find Save Clipboard as RTF and assign a shortcut, for example Control-Option-Command-S. Assign a different shortcut to the Downloads version if wanted.
5. Copy some text, then use the shortcut or the app's Services menu. If macOS requests access to Desktop or Downloads, allow it for this action.

Downloaded executable code may be blocked by macOS security checks. Inspect the included source before deciding whether to run it. This package does not disable security protections.

## Source and behavior

The helper reads the current clipboard only when you invoke it, then writes an RTF file to the selected folder. It has no clipboard history or background monitor. It does not intentionally send clipboard content to a service. macOS's HTML importer may load referenced web resources when processing copied HTML.

To build the helper yourself with Apple's command-line developer tools:

    swiftc SaveClipboard.swift -o save-clipboard-rtf

Replace the binary in each workflow's Contents/Resources folder. Building on an Intel Mac produces an Intel helper; the included prebuilt helper is Apple silicon only.

## Remove

Delete the installed workflow bundles from ~/Library/Services and remove their keyboard shortcuts.
