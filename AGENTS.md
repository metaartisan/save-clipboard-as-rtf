# SaveClipNote versioning

- After each change to the SaveClipNote app, bump the patch component of the marketing version in SaveClipNoteApp/project.yml and sync the version in the active Xcode project.
- Update the Finder comment on the SaveClipNoteApp folder to begin with v<marketing version>. Preserve any existing comment text after the version and verify the result in Finder.
- Release builds reserve the next build number. Debug builds display the latest Release build number or the configured floor before the first Release build.
