#!/usr/bin/env python3
"""Compare actual Godot mixed PCM at translated and rotated camera positions."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    args = parser.parse_args()
    project = Path(__file__).resolve().parents[3]
    results = {}
    with tempfile.TemporaryDirectory(prefix="sm64-positioned-audio-") as temporary:
        for case in ["origin", "far", "far_rotated", "left", "distant", "legacy_far"]:
            env = {**os.environ, "XDG_DATA_HOME": temporary, "SM64_POSITIONED_SOUND_CASE": case}
            run = subprocess.run([args.godot, "--headless", "--path", str(project),
                                  "--log-file", str(Path(temporary) / (case + ".log")),
                                  "res://tests/positioned_sound_capture.tscn"],
                                 env=env, capture_output=True, text=True, timeout=15, check=True)
            line = next((line for line in run.stdout.splitlines() if line.startswith("POSITIONED_SOUND_RESULT ")), None)
            if line is None:
                raise RuntimeError(run.stdout + run.stderr)
            results[case] = json.loads(line.split(" ", 1)[1])
    energy = lambda case: results[case]["left"] + results[case]["right"]
    checks = [
        (energy("origin") > 0.01, "nearby manual SFX are audible"),
        (results["origin"]["hash"] == results["far"]["hash"], "world translation preserves exact mixed PCM"),
        (results["origin"]["hash"] == results["far_rotated"]["hash"], "camera rotation preserves listener-relative PCM"),
        (results["origin"]["right"] > results["origin"]["left"] and results["left"]["left"] > results["left"]["right"], "camera-space left/right pan is correct"),
        (energy("origin") > energy("distant"), "actual distance still attenuates SFX"),
        (energy("far") > energy("legacy_far") * 4, "nearby far-from-origin SFX avoid the old volume loss"),
    ]
    for ok, message in checks:
        print(("PASS " if ok else "FAIL ") + message)
    print("Positioned audio: %d checks, %d failures" % (len(checks), sum(not ok for ok, _ in checks)))
    if not all(ok for ok, _ in checks):
        print(json.dumps(results, indent=2))
        raise SystemExit(1)


if __name__ == "__main__":
    main()
