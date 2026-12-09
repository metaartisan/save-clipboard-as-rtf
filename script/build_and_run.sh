#!/bin/bash
set -euo pipefail
root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
build="${SAVECLIPNOTE_BUILD_DIR:-$root/.build}"
app="$build/Build/Products/Debug/SaveClipNote.app"
mode="${1:-run}"

case "$mode" in
    run|--verify|--debug|--logs|--telemetry|--build-only) ;;
    *) echo "Usage: $0 [--verify|--debug|--logs|--telemetry|--build-only]" >&2; exit 2 ;;
esac

xcodegen generate --spec "$root/SaveClipNoteApp/project.yml"
xcodebuild -project "$root/SaveClipNoteApp/SaveClipNote.xcodeproj" -scheme SaveClipNote \
    -configuration Debug -derivedDataPath "$build" CODE_SIGN_IDENTITY=- \
    CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
[ "$mode" != --build-only ] || exit 0

/usr/bin/pkill -x SaveClipNote || true
case "$mode" in
    --debug) exec /usr/bin/xcrun lldb -- "$app/Contents/MacOS/SaveClipNote" ;;
    *)
        /usr/bin/open -n "$app"
        if [ "$mode" = --verify ]; then
            for attempt in 1 2 3 4 5; do
                /usr/bin/pgrep -x SaveClipNote && exit 0
                /bin/sleep 1
            done
            exit 1
        elif [ "$mode" = --logs ] || [ "$mode" = --telemetry ]; then
            exec /usr/bin/log stream --info --style compact --predicate 'process == "SaveClipNote"'
        fi
        ;;
esac
