# Standalone macOS workflows

These workflows run through macOS Services and can save clips while SaveClipNote is closed. The supplied helpers are built for Apple silicon.

1. On GitHub, choose **Code → Download ZIP** and unzip the repository archive.
2. In Finder, choose **Go → Go to Folder** and enter `~/Library/Services`. Create the `Services` folder if needed.
3. Copy the workflow bundles you want into that folder. Keep each `.workflow` bundle intact.
4. In **System Settings → Keyboard → Keyboard Shortcuts → Services**, enable the actions you want and assign a shortcut. Use a different shortcut from SaveClipNote’s if you use both.

| Workflow | What it does |
| --- | --- |
| `ClipNotes.workflow` | Saves inside a selected Finder folder or beside a selected file. |
| `Save Clipboard as RTF.workflow` | Saves plain text as Markdown, formatted text as RTF, and images as RTFD on the Desktop. It also tries to write a text line count in Finder Comments. |
| `Save Clipboard as RTF to Downloads.workflow` | Saves clipboard text as RTF in Downloads. |

For the Finder action, copy a clip, Control-click a folder or file, and choose **Quick Actions → ClipNotes**. If the action is hidden, choose **Customize** under Quick Actions and enable it. This action needs a Finder selection when invoked.

To rebuild and self-test the helpers for your Mac, run `./ClipNotes.ai.build/build.sh`. To uninstall a workflow, move it out of `~/Library/Services` and clear its shortcut in System Settings.
