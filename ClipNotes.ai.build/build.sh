#!/bin/bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "$0")/.." && pwd)"
build_dir="$(mktemp -d "${TMPDIR:-/tmp}/clipnotes-build.XXXXXX")"
trap 'rm -rf -- "$build_dir"' EXIT

workflows=(
  "Save Clipboard as RTF.workflow"
  "Save Clipboard as RTF to Downloads.workflow"
)

for index in "${!workflows[@]}"; do
  resources="$project_dir/${workflows[$index]}/Contents/Resources"
  flags=()
  if [[ $index == 0 ]]; then flags=(-parse-as-library); fi
  /usr/bin/xcrun swiftc -module-cache-path "$build_dir/cache" ${flags[@]+"${flags[@]}"} \
    "$resources/SaveClipboard.swift" -o "$build_dir/clipnotes-$index"
  "$build_dir/clipnotes-$index" --self-test
done

finder_resources="$project_dir/ClipNotes.workflow/Contents/Resources"
# Both entry points share the original clipboard parsing and naming rules.
cat "$project_dir/Save Clipboard as RTF.workflow/Contents/Resources/SaveClipboard.swift" \
  "$finder_resources/main.swift" > "$build_dir/main.swift"
/usr/bin/xcrun swiftc -module-cache-path "$build_dir/cache" -D CLIPNOTES_FINDER \
  "$build_dir/main.swift" -o "$build_dir/clipnotes-finder"
"$build_dir/clipnotes-finder" --self-test

for index in "${!workflows[@]}"; do
  resources="$project_dir/${workflows[$index]}/Contents/Resources"
  /usr/bin/install -m 755 "$build_dir/clipnotes-$index" "$resources/save-clipboard-rtf"
done

/usr/bin/install -m 755 "$build_dir/clipnotes-finder" "$finder_resources/clipnotes-finder"
