#!/usr/bin/env python3
# AI 2026.12.07 - Reserve build numbers for Release and reuse them in Debug.
import fcntl
import os
from pathlib import Path
import re
import sys
import tempfile


def build_number(text: str) -> int:
    if re.fullmatch(r"[0-9]+", text) is None:
        raise ValueError(f"Expected a whole build number, found {text!r}")
    return int(text)


def current_build_number(counter: Path, minimum: int) -> int:
    try:
        previous = build_number(counter.read_text(encoding="utf-8").strip())
    except FileNotFoundError:
        return minimum
    return max(previous, minimum)


def next_build_number(counter: Path, minimum: int) -> int:
    counter.parent.mkdir(parents=True, exist_ok=True)
    with counter.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        number = current_build_number(counter, minimum) + 1
        with tempfile.NamedTemporaryFile(
            dir=counter.parent, mode="w", encoding="utf-8", delete=False
        ) as pending:
            pending_path = Path(pending.name)
            try:
                pending.write(f"{number}\n")
                pending.close()
                pending_path.replace(counter)
            finally:
                pending_path.unlink(missing_ok=True)
        return number


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit("Usage: bump_build_number.py HEADER_PATH MINIMUM_BUILD_NUMBER CONFIGURATION")

    header = Path(sys.argv[1])
    default_counter = Path.home() / "Library" / "Application Support" / "SaveClipNote Build" / "build-number"
    counter = Path(os.environ.get("SAVECLIPNOTE_BUILD_NUMBER_FILE") or default_counter).expanduser()
    try:
        minimum = build_number(sys.argv[2])
        if sys.argv[3] == "Release":
            number = next_build_number(counter, minimum)
        else:
            number = current_build_number(counter, minimum)
        header.parent.mkdir(parents=True, exist_ok=True)
        header.write_text(f"#define SAVECLIPNOTE_BUILD_NUMBER {number}\n", encoding="utf-8")
    except (OSError, ValueError) as error:
        sys.exit(f"error: Could not set the SaveClipNote build number: {error}")
    print(f"SaveClipNote build number: {number}")
