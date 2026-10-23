#!/usr/bin/env python3
"""Build libsm64's external-object carry fix using a local SM64 decomp checkout."""
import argparse
import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

PINNED_REVISION = "fd11813208272b4271d92bd92feb8f3fdbe61be5"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("libsm64_source", type=Path)
    parser.add_argument("sm64_decomp", type=Path)
    parser.add_argument("--windows", action="store_true")
    args = parser.parse_args()
    source = args.libsm64_source.resolve()
    decomp = args.sm64_decomp.resolve()
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=source, text=True).strip()
    if revision != PINNED_REVISION:
        raise SystemExit(f"Expected libsm64 {PINNED_REVISION}, got {revision}")
    patch = Path(__file__).with_name("libsm64-carry.patch").resolve()
    already_applied = subprocess.run(["git", "apply", "--reverse", "--check", str(patch)], cwd=source, capture_output=True).returncode == 0
    if not already_applied:
        subprocess.run(["git", "apply", "--check", str(patch)], cwd=source, check=True)
        subprocess.run(["git", "apply", str(patch)], cwd=source, check=True)
    # Preserve the hand API when rebuilding the carry runtime.
    hand_patch = Path(__file__).with_name("libsm64-hands.patch").resolve()
    if subprocess.run(["git", "apply", "--reverse", "--check", str(hand_patch)], cwd=source, capture_output=True).returncode != 0:
        subprocess.run(["git", "apply", "--check", str(hand_patch)], cwd=source, check=True)
        subprocess.run(["git", "apply", str(hand_patch)], cwd=source, check=True)
    music_patch = Path(__file__).with_name("libsm64-stop-music.patch").resolve()
    if subprocess.run(["git", "apply", "--reverse", "--check", str(music_patch)], cwd=source, capture_output=True).returncode:
        subprocess.run(["git", "apply", "--check", str(music_patch)], cwd=source, check=True)
        subprocess.run(["git", "apply", str(music_patch)], cwd=source, check=True)
    wing_patch = Path(__file__).with_name("libsm64-metal-wing-uv.patch").resolve()
    if subprocess.run(["git", "apply", "--reverse", "--check", str(wing_patch)], cwd=source, capture_output=True).returncode:
        subprocess.run(["git", "apply", "--check", str(wing_patch)], cwd=source, check=True)
        subprocess.run(["git", "apply", str(wing_patch)], cwd=source, check=True)
    texture_state_patch = Path(__file__).with_name("libsm64-texture-state-reset.patch").resolve()
    if subprocess.run(["git", "apply", "--reverse", "--check", str(texture_state_patch)], cwd=source, capture_output=True).returncode:
        subprocess.run(["git", "apply", "--check", str(texture_state_patch)], cwd=source, check=True)
        subprocess.run(["git", "apply", str(texture_state_patch)], cwd=source, check=True)
    cap_lists_patch = Path(__file__).with_name("libsm64-cap-display-lists.patch").resolve()
    if subprocess.run(["git", "apply", "--reverse", "--check", str(cap_lists_patch)], cwd=source, capture_output=True).returncode:
        subprocess.run(["git", "apply", "--check", str(cap_lists_patch)], cwd=source, check=True)
        subprocess.run(["git", "apply", str(cap_lists_patch)], cwd=source, check=True)
    null_animation_patch = Path(__file__).with_name("libsm64-null-animation.patch").resolve()
    if subprocess.run(["git", "apply", "--reverse", "--check", str(null_animation_patch)], cwd=source, capture_output=True).returncode:
        subprocess.run(["git", "apply", "--check", str(null_animation_patch)], cwd=source, check=True)
        subprocess.run(["git", "apply", str(null_animation_patch)], cwd=source, check=True)
    # Use local geometry and upstream's importer; textures still come from the ROM.
    # Newer decomp revisions call the texture byte type Texture instead of u8.
    spec = importlib.util.spec_from_file_location("mario_import", source / "import-mario-geo.py")
    importer = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(importer)
    with tempfile.TemporaryDirectory(prefix="libsm64-carry-") as temporary:
        model = Path(temporary) / "model.inc.c"
        model.write_text((decomp / "actors/mario/model.inc.c").read_text().replace(
            "ALIGNED8 static const Texture mario_", "ALIGNED8 static const u8 mario_"))
        importer.GEO_URL = (decomp / "actors/mario/geo.inc.c").as_uri()
        importer.MODEL_URL = model.as_uri()
        original_directory = Path.cwd()
        try:
            os.chdir(source)
            importer.main()
        finally:
            os.chdir(original_directory)
    options = ["OS=Windows_NT", "CC=x86_64-w64-mingw32-gcc", "BUILD_DIR=build-windows", "DIST_DIR=dist-windows"] if args.windows else ["CC=gcc"]
    subprocess.run(["make", "-j4", *options, "lib"], cwd=source, check=True)
    filename = "sm64.dll" if args.windows else "libsm64.so"
    built = source / ("dist-windows" if args.windows else "dist") / filename
    target = Path(__file__).resolve().parents[2] / "addons/libsm64_godot/extension/bin" / filename
    staged = target.with_name(target.name + ".carry-new")
    shutil.copy2(built, staged)
    os.replace(staged, target)
    print(f"Installed {target}; restart the game to load the rebuilt library.")


if __name__ == "__main__":
    main()
