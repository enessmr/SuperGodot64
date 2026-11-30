#!/usr/bin/env python3
"""Install the Yoshi rider pose patch into the already prepared libsm64 source."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess


SCRIPTS = Path(__file__).resolve().parent
PROJECT = SCRIPTS.parents[1]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("native", type=Path, help="libsm64 source used by this project")
    args = parser.parse_args()
    native = args.native.resolve()
    patch = SCRIPTS / "libsm64-yoshi-rider.patch"
    if subprocess.run(["git", "apply", "--reverse", "--check", str(patch)], cwd=native, capture_output=True).returncode:
        subprocess.run(["git", "apply", "--check", str(patch)], cwd=native, check=True)
        subprocess.run(["git", "apply", str(patch)], cwd=native, check=True)
    shutil.copy2(SCRIPTS / "yoshi_rider_animations.h", native / "src/yoshi_rider_animations.h")

    destinations = [("gcc", "build", "dist", PROJECT / "addons/libsm64_godot/extension/bin/libsm64.so")]
    ndk_root = os.environ.get("ANDROID_NDK_HOME") or os.environ.get("ANDROID_NDK_ROOT")
    if ndk_root:
        android_cc = Path(ndk_root) / "toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang"
        if android_cc.exists():
            destinations.append((str(android_cc), "build-petari-android", "dist-petari-android", PROJECT / "addons/libsm64_godot/extension/bin/android/arm64/libsm64.so"))
    for cc, build_dir, dist_dir, destination in destinations:
        subprocess.run(["make", "-j4", f"CC={cc}", f"BUILD_DIR={build_dir}", f"DIST_DIR={dist_dir}", "lib"], cwd=native, check=True)
        staged = destination.with_name(destination.name + ".yoshi-new")
        shutil.copy2(native / dist_dir / "libsm64.so", staged)
        os.replace(staged, destination)
        print("Installed", destination)


if __name__ == "__main__":
    main()
