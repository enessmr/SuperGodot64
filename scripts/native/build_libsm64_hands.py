#!/usr/bin/env python3
"""Rebuild Linux LibSM64 and its Godot binding with carry and hand-pose support."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys

BINDING_REVISION = "7d7be1e28ba67b10a506dc25ae82f79ce6ed7c27"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binding_source", type=Path)
    parser.add_argument("sm64_decomp", type=Path)
    args = parser.parse_args()
    source = args.binding_source.resolve()
    scripts = Path(__file__).resolve().parent
    native = source / "extension/libsm64"
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=source, text=True).strip()
    if revision != BINDING_REVISION:
        raise SystemExit(f"Expected binding {BINDING_REVISION}, got {revision}")
    patch = scripts / "libsm64-godot-hands.patch"
    if subprocess.run(["git", "apply", "--reverse", "--check", str(patch)], cwd=source, capture_output=True).returncode:
        subprocess.run(["git", "apply", "--check", str(patch)], cwd=source, check=True)
        subprocess.run(["git", "apply", str(patch)], cwd=source, check=True)
    music_patch = Path(__file__).with_name("libsm64-godot-stop-music.patch").resolve()
    if subprocess.run(["git", "apply", "--reverse", "--check", str(music_patch)], cwd=source, capture_output=True).returncode:
        subprocess.run(["git", "apply", "--check", str(music_patch)], cwd=source, check=True)
        subprocess.run(["git", "apply", str(music_patch)], cwd=source, check=True)
    alpha_patch = Path(__file__).with_name("libsm64-godot-wing-alpha.patch").resolve()
    if subprocess.run(["git", "apply", "--reverse", "--check", str(alpha_patch)], cwd=source, capture_output=True).returncode:
        subprocess.run(["git", "apply", "--check", str(alpha_patch)], cwd=source, check=True)
        subprocess.run(["git", "apply", str(alpha_patch)], cwd=source, check=True)
    interpolation_patch = scripts / "libsm64-godot-cap-interpolation.patch"
    if subprocess.run(["git", "apply", "--reverse", "--check", str(interpolation_patch)], cwd=source, capture_output=True).returncode:
        subprocess.run(["git", "apply", "--check", str(interpolation_patch)], cwd=source, check=True)
        subprocess.run(["git", "apply", str(interpolation_patch)], cwd=source, check=True)
    subprocess.run([sys.executable, str(scripts / "build_libsm64_carry.py"),
                    str(native), str(args.sm64_decomp.resolve())], check=True)
    extension = source / "extension"
    shutil.copy2(scripts / "hand-build-profile.json", extension / "hand-build-profile.json")
    for target in ("template_debug", "template_release"):
        subprocess.run([sys.executable, "-m", "SCons", "-j4", "platform=linux",
                        f"target={target}", "use_llvm=yes",
                        "build_profile=hand-build-profile.json"], cwd=extension, check=True)
    destination = scripts.parents[1] / "addons/libsm64_godot/extension/bin"
    for target in ("template_debug", "template_release"):
        filename = f"libsm64gd.linux.{target}.x86_64.so"
        built = source / "addons/libsm64_godot/extension/bin" / filename
        staged = destination / (filename + ".hands-new")
        shutil.copy2(built, staged)
        os.replace(staged, destination / filename)
    print("Installed Linux runtime and bindings. Restart Godot to load them.")


if __name__ == "__main__":
    main()
