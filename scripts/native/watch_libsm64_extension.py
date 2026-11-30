#!/usr/bin/env python3
"""Rebuild the Linux LibSM64 GDExtension when its native sources change.

Run this beside an open Godot editor. The extension's reloadable flag lets the
editor pick up each completed debug build without restarting the editor.
"""

import argparse
from pathlib import Path
import subprocess
import sys
import time


ROOT = Path(__file__).resolve().parents[2]
NATIVE_BUILD = ROOT / ".godot/native_build/libsm64-godot"
BUILD_SCRIPT = ROOT / "scripts/native/build_libsm64_embedded_sequence.py"
SOURCE_SUFFIXES = {".c", ".cpp", ".h", ".hpp", ".m64", ".patch", ".py"}


def source_files():
    roots = (
        NATIVE_BUILD / "extension/src",
        NATIVE_BUILD / "extension/libsm64/src",
        ROOT / "scripts/native",
    )
    for root in roots:
        if root.is_dir():
            yield from (path for path in root.rglob("*")
                        if path.is_file() and path.suffix in SOURCE_SUFFIXES)
    yield BUILD_SCRIPT
    yield Path(__file__)


def snapshot() -> dict[Path, tuple[int, int]]:
    return {path: (path.stat().st_mtime_ns, path.stat().st_size)
            for path in source_files() if path.exists()}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--interval", type=float, default=0.75,
                        help="Seconds between source checks (default: 0.75)")
    args = parser.parse_args()
    if args.interval <= 0:
        parser.error("--interval must be positive")
    if not (NATIVE_BUILD / "extension/src").is_dir():
        parser.error(f"Native source checkout is missing: {NATIVE_BUILD}")

    previous = snapshot()
    print("Watching LibSM64 native and GDExtension sources. Press Ctrl+C to stop.", flush=True)
    try:
        while True:
            time.sleep(args.interval)
            current = snapshot()
            if current == previous:
                continue
            # Wait until an editor/save operation has finished writing files.
            time.sleep(0.4)
            current = snapshot()
            changed = sorted(set(previous) ^ set(current) |
                             {path for path in previous.keys() & current.keys()
                              if previous[path] != current[path]})
            print("Changed: " + ", ".join(str(path.relative_to(ROOT))
                                           for path in changed), flush=True)
            result = subprocess.run([sys.executable, str(BUILD_SCRIPT)], cwd=ROOT)
            print("Build complete; Godot editor will reload the extension."
                  if result.returncode == 0 else
                  f"Build failed ({result.returncode}); waiting for another source change.",
                  flush=True)
            previous = snapshot()
    except KeyboardInterrupt:
        print("Stopped watching.")
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
