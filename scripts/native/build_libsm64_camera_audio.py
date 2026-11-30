#!/usr/bin/env python3
"""Rebuild Linux libsm64 and Godot bindings with original Lakitu and per-SFX pitch."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys

BINDING_REVISION = "7d7be1e28ba67b10a506dc25ae82f79ce6ed7c27"
NATIVE_REVISION = "fd11813208272b4271d92bd92feb8f3fdbe61be5"


def apply_once(source, patch):
    if subprocess.run(["git", "apply", "--reverse", "--check", str(patch)], cwd=source, capture_output=True).returncode == 0:
        return
    if subprocess.run(["git", "apply", "--check", str(patch)], cwd=source, capture_output=True).returncode == 0:
        subprocess.run(["git", "apply", str(patch)], cwd=source, check=True)
        return
    # Patch context drifted because sibling patches already changed these
    # files in the working tree. Verify the change is already present instead
    # of failing the whole build.
    if patch.suffix == ".patch":
        text = patch.read_text()
        additions = [line[1:] for line in text.splitlines() if line.startswith("+") and not line.startswith("+++")]
        if additions:
            haystack = subprocess.run(["git", "grep", "-F", "-e", additions[0], "--", "."], cwd=source, capture_output=True, text=True).stdout
            if haystack:
                return
    raise SystemExit(f"patch does not apply and is not already present: {patch}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binding_source", type=Path)
    parser.add_argument("sm64_decomp", type=Path)
    args = parser.parse_args()
    source = args.binding_source.resolve()
    native = source / "extension/libsm64"
    scripts = Path(__file__).resolve().parent
    for directory, revision in [(source, BINDING_REVISION), (native, NATIVE_REVISION)]:
        actual = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=directory, text=True).strip()
        if actual != revision:
            raise SystemExit(f"Expected {directory} at {revision}; got {actual}")
    native_patch = scripts / "libsm64-lakitu-pitch.patch"
    luigi_voice_patch = scripts / "libsm64-luigi-voice.patch"
    binding_patch = scripts / "libsm64-godot-lakitu-pitch.patch"
    native_start_patch = scripts / "libsm64-camera-start-view.patch"
    binding_start_patch = scripts / "libsm64-godot-camera-start-view.patch"
    binding_sources_patch = scripts / "libsm64-godot-sound-sources.patch"
    native_sources_patch = scripts / "libsm64-sound-sources.patch"
    native_sources_done = subprocess.run(["git", "apply", "--reverse", "--check", str(native_sources_patch)], cwd=native, capture_output=True).returncode == 0
    binding_sources_done = subprocess.run(["git", "apply", "--reverse", "--check", str(binding_sources_patch)], cwd=source, capture_output=True).returncode == 0
    native_start_done = subprocess.run(["git", "apply", "--reverse", "--check", str(native_start_patch)], cwd=native, capture_output=True).returncode == 0
    binding_start_done = binding_sources_done or subprocess.run(["git", "apply", "--reverse", "--check", str(binding_start_patch)], cwd=source, capture_output=True).returncode == 0
    native_done = native_start_done or subprocess.run(["git", "apply", "--reverse", "--check", str(native_patch)], cwd=native, capture_output=True).returncode == 0
    binding_done = binding_start_done or subprocess.run(["git", "apply", "--reverse", "--check", str(binding_patch)], cwd=source, capture_output=True).returncode == 0
    # New API declarations change context around earlier patches. Once the
    # combined patch is present, don't try to reapply its prerequisites.
    if not native_done:
        for name in ["carry", "hands", "stop-music", "metal-wing-uv", "texture-state-reset", "cap-display-lists"]:
            apply_once(native, scripts / f"libsm64-{name}.patch")
        apply_once(native, native_patch)
    apply_once(native, luigi_voice_patch)
    apply_once(native, scripts / "libsm64-water-channels.patch")
    if not binding_done:
        for name in ["hands", "stop-music", "wing-alpha", "cap-interpolation"]:
            apply_once(source, scripts / f"libsm64-godot-{name}.patch")
        apply_once(source, binding_patch)
    apply_once(native, native_start_patch)
    starting_cap_patch = scripts / "libsm64-starting-cap.patch"
    starting_cap_done = native_sources_done or subprocess.run(["git", "apply", "--reverse", "--check", str(starting_cap_patch)], cwd=native, capture_output=True).returncode == 0
    if not starting_cap_done:
        apply_once(native, scripts / "libsm64-cap-pickup-voice.patch")
    if not binding_sources_done:
        apply_once(source, binding_start_patch)
    apply_once(source, scripts / "libsm64-godot-audio-buffering.patch")
    apply_once(source, scripts / "libsm64-godot-water-channels.patch")
    apply_once(source, scripts / "libsm64-godot-audio-stability.patch")
    if not binding_sources_done:
        apply_once(source, scripts / "libsm64-godot-positioned-audio.patch")
    if not starting_cap_done:
        apply_once(native, scripts / "libsm64-pause-camera.patch")
    binding_starting_patch = scripts / "libsm64-godot-starting-cap.patch"
    binding_starting_done = binding_sources_done or subprocess.run(["git", "apply", "--reverse", "--check", str(binding_starting_patch)], cwd=source, capture_output=True).returncode == 0
    if not binding_starting_done:
        apply_once(source, scripts / "libsm64-godot-pause-camera.patch")
    if not native_sources_done:
        apply_once(native, starting_cap_patch)
    if not binding_sources_done:
        apply_once(source, scripts / "libsm64-godot-starting-cap.patch")
    if not native_sources_done:
        apply_once(native, scripts / "libsm64-star-collection.patch")
    if not binding_sources_done:
        apply_once(source, scripts / "libsm64-godot-star-collection.patch")
    # Intro adds declarations beside warp requests, changing the earlier
    # patch's context. Its successful reverse check proves that prerequisite.
    native_save_done = subprocess.run(["git", "apply", "--reverse", "--check", str(scripts / "libsm64-save-dialog.patch")], cwd=native, capture_output=True).returncode == 0
    binding_save_done = subprocess.run(["git", "apply", "--reverse", "--check", str(scripts / "libsm64-godot-save-dialog.patch")], cwd=source, capture_output=True).returncode == 0
    native_intro_done = native_save_done or subprocess.run(["git", "apply", "--reverse", "--check", str(scripts / "libsm64-new-game-intro.patch")], cwd=native, capture_output=True).returncode == 0
    binding_intro_done = binding_save_done or subprocess.run(["git", "apply", "--reverse", "--check", str(scripts / "libsm64-godot-new-game-intro.patch")], cwd=source, capture_output=True).returncode == 0
    if not native_intro_done:
        apply_once(native, scripts / "libsm64-warp-requests.patch")
    apply_once(native, scripts / "libsm64-object-initialization.patch")
    apply_once(native, scripts / "libsm64-music-queue.patch")
    if not binding_intro_done:
        apply_once(source, scripts / "libsm64-godot-warp-requests.patch")
    apply_once(native, scripts / "libsm64-sound-sources.patch")
    apply_once(source, scripts / "libsm64-godot-sound-sources.patch")
    # Scene-change audio hardening is applied directly to the working tree.
    if not native_save_done:
        apply_once(native, scripts / "libsm64-new-game-intro.patch")
    if not binding_save_done:
        apply_once(source, scripts / "libsm64-godot-new-game-intro.patch")
    apply_once(native, scripts / "libsm64-save-dialog.patch")
    apply_once(source, scripts / "libsm64-godot-save-dialog.patch")
    # Imports the existing Mario geometry locally and builds/installs native .so.
    subprocess.run([sys.executable, str(scripts / "build_libsm64_carry.py"), str(native), str(args.sm64_decomp.resolve())], check=True)
    extension = source / "extension"
    shutil.copy2(scripts / "hand-build-profile.json", extension / "hand-build-profile.json")
    destination = scripts.parents[1] / "addons/libsm64_godot/extension/bin"
    for target in ["template_debug", "template_release"]:
        subprocess.run([sys.executable, "-m", "SCons", "-j4", "platform=linux", f"target={target}", "use_llvm=yes", "build_profile=hand-build-profile.json"], cwd=extension, check=True)
        filename = f"libsm64gd.linux.{target}.x86_64.so"
        staged = destination / (filename + ".camera-audio-new")
        shutil.copy2(source / "addons/libsm64_godot/extension/bin" / filename, staged)
        os.replace(staged, destination / filename)
    print("Installed Linux libsm64 plus debug/release bindings. Restart Godot to load the new native APIs.")


if __name__ == "__main__":
    main()
