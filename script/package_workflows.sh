#!/bin/bash
set -euo pipefail
root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
destination="${1:?output ZIP path required}"
staging="$(mktemp -d "${TMPDIR:-/tmp}/saveclipnote-export.XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT

cd "$root"
for workflow in "ClipNotes.workflow" "Save Clipboard as RTF.workflow" "Save Clipboard as RTF to Downloads.workflow"; do
    /bin/cp -Rp "$workflow" "$staging/"
done
/bin/cp MANUAL.md LICENSE LICENSE-MIT LICENSE-APACHE "$staging/"
/bin/mkdir -p "$staging/SaveClipNote.site"
/bin/cp -R SaveClipNote.site/assets "$staging/SaveClipNote.site/"
cd "$staging"
/usr/bin/zip -Xqr QuickActions.zip . -x '*/.DS_Store' '*.DS_Store'
/bin/mkdir -p "$(dirname -- "$destination")"
if ! /usr/bin/cmp -s QuickActions.zip "$destination"; then
    /bin/mv -f QuickActions.zip "$destination"
fi
