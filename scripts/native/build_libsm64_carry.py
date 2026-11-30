#!/usr/bin/env python3
"""Build libsm64's external-object carry fix using a local SM64 decomp checkout."""
import argparse
import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

PINNED_REVISION = "fd11813208272b4271d92bd92feb8f3fdbe61be5"


def apply_once(source: Path, patch: Path) -> None:
    if subprocess.run(["git", "apply", "--reverse", "--check", str(patch)], cwd=source, capture_output=True).returncode == 0:
        return
    if subprocess.run(["git", "apply", "--check", str(patch)], cwd=source, capture_output=True).returncode == 0:
        subprocess.run(["git", "apply", str(patch)], cwd=source, check=True)
        return
    additions = [line[1:] for line in patch.read_text().splitlines() if line.startswith("+") and not line.startswith("+++") and line[1:].strip()]
    if additions:
        present = subprocess.run(["git", "grep", "-F", "-e", additions[0], "--", "."], cwd=source, capture_output=True).stdout
        if present:
            return
    raise SystemExit(f"patch does not apply and is not already present: {patch}")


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
    apply_once(source, patch)
    # Preserve the hand API when rebuilding the carry runtime.
    hand_patch = Path(__file__).with_name("libsm64-hands.patch").resolve()
    apply_once(source, hand_patch)
    music_patch = Path(__file__).with_name("libsm64-stop-music.patch").resolve()
    apply_once(source, music_patch)
    wing_patch = Path(__file__).with_name("libsm64-metal-wing-uv.patch").resolve()
    apply_once(source, wing_patch)
    texture_state_patch = Path(__file__).with_name("libsm64-texture-state-reset.patch").resolve()
    apply_once(source, texture_state_patch)
    cap_lists_patch = Path(__file__).with_name("libsm64-cap-display-lists.patch").resolve()
    apply_once(source, cap_lists_patch)
    null_animation_patch = Path(__file__).with_name("libsm64-null-animation.patch").resolve()
    apply_once(source, null_animation_patch)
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
    # Add Coop Deluxe Luigi to the same compiled Mario geometry/geo units.
    luigi_prepare = Path(__file__).with_name("prepare_coopdx_luigi_fast3d.py")
    subprocess.run(
        [sys.executable, str(luigi_prepare), str(source), str(decomp / "actors/mario/model.inc.c")],
        check=True,
    )
    options = ["OS=Windows_NT", "CC=x86_64-w64-mingw32-gcc", "BUILD_DIR=build-windows", "DIST_DIR=dist-windows"] if args.windows else ["CC=gcc"]
    from build_libsm64_petari_spin import install_sources
    install_sources(source)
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
