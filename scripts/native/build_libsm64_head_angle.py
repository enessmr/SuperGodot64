#!/usr/bin/env python3
"""Build matching Linux libsm64 and Godot binding with Mario head-angle control."""

import os
from pathlib import Path
import shutil
import subprocess
import sys


PROJECT = Path(__file__).resolve().parents[2]
SCRIPTS = Path(__file__).resolve().parent
SOURCE = PROJECT / ".godot/native_build/libsm64-godot"
EXTENSION = SOURCE / "extension"
NATIVE = EXTENSION / "libsm64"
DESTINATION = PROJECT / "addons/libsm64_godot/extension/bin"


def install_patch(directory: Path, patch: Path) -> None:
    if subprocess.run(
        ["git", "apply", "--reverse", "--check", str(patch)],
        cwd=directory,
        capture_output=True,
    ).returncode:
        subprocess.run(["git", "apply", "--check", str(patch)], cwd=directory, check=True)
        subprocess.run(["git", "apply", str(patch)], cwd=directory, check=True)


def stage(source: Path, destination: Path) -> None:
    temporary = destination.with_name(destination.name + ".head-angle-new")
    shutil.copy2(source, temporary)
    os.replace(temporary, destination)
    print("Installed", destination, flush=True)


def main() -> None:
    install_patch(NATIVE, SCRIPTS / "libsm64-head-angle-persistence.patch")
    install_patch(SOURCE, SCRIPTS / "libsm64-godot-head-angle.patch")
    subprocess.run(["make", "-j4", "CC=gcc", "BUILD_DIR=build", "DIST_DIR=dist", "lib"], cwd=NATIVE, check=True)
    stage(NATIVE / "dist/libsm64.so", DESTINATION / "libsm64.so")

    shutil.copy2(SCRIPTS / "hand-build-profile.json", EXTENSION / "hand-build-profile.json")
    environment = os.environ.copy()
    environment["PYTHONPATH"] = str(PROJECT / ".godot/native_build/python") + os.pathsep + environment.get("PYTHONPATH", "")
    for target in ("template_debug", "template_release"):
        subprocess.run(
            ["scons", "-j4", "platform=linux", f"target={target}", "arch=x86_64", "use_llvm=yes", "build_profile=hand-build-profile.json"],
            cwd=EXTENSION,
            env=environment,
            check=True,
        )
        name = f"libsm64gd.linux.{target}.x86_64.so"
        stage(SOURCE / "addons/libsm64_godot/extension/bin" / name, DESTINATION / name)


if __name__ == "__main__":
    main()
