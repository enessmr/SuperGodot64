#!/usr/bin/env python3
"""Measure the actual native mixer output for pitched SFX (requires NumPy)."""
import argparse
import ctypes as ct
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import numpy as np


def capture(library, rom_path, pitch, positioned=False, legacy=False):
    lib = ct.CDLL(str(library))
    rom = (ct.c_uint8 * 8388608).from_buffer_copy(rom_path.read_bytes())
    texture = (ct.c_uint8 * (704 * 64 * 4))()
    lib.sm64_global_init(rom, texture)
    lib.sm64_audio_init(rom)
    lib.sm64_play_sound_global_with_pitch.argtypes = [ct.c_int32, ct.c_float]
    lib.sm64_play_sound_with_pitch.argtypes = [ct.c_int32, ct.POINTER(ct.c_float), ct.c_float]
    buffer = (ct.c_int16 * (544 * 4))()
    for _ in range(10):
        lib.sm64_audio_tick(0, 2200, buffer)
    sound = 0x700E0081  # SOUND_MENU_CAMERA_BUZZ, including SOUND_STATUS_WAITING.
    if legacy:
        lib.sm64_play_sound_global(sound)
    elif positioned:
        lib.sm64_play_sound_with_pitch(sound, (ct.c_float * 3)(0, 0, 0), pitch)
    else:
        lib.sm64_play_sound_global_with_pitch(sound, pitch)
    samples = []
    for _ in range(20):
        count = lib.sm64_audio_tick(0, 2200, buffer)
        samples.extend(np.ctypeslib.as_array(buffer)[:count * 4].reshape(-1, 2).mean(axis=1))
    signal = np.array(samples)
    spectrum = np.abs(np.fft.rfft(signal)) ** 2
    frequencies = np.fft.rfftfreq(len(signal), 1 / 32000)
    result = {
        "energy": float(np.mean(signal * signal)),
        "peak": float(frequencies[np.argmax(spectrum)]),
        "hash": hashlib.sha256(signal.tobytes()).hexdigest(),
    }
    lib.sm64_global_terminate()
    return result


def main():
    root = Path(__file__).resolve().parents[3]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library", type=Path, default=root / "addons/libsm64_godot/extension/bin/libsm64.so")
    parser.add_argument("--rom", type=Path, default=root / "Super Mario 64 (USA).z64")
    parser.add_argument("--capture", type=float)
    parser.add_argument("--positioned", action="store_true")
    parser.add_argument("--legacy", action="store_true")
    args = parser.parse_args()
    if args.capture is not None:
        print(json.dumps(capture(args.library, args.rom, args.capture, args.positioned, args.legacy)))
        return
    def sample(pitch, *flags):
        command = [sys.executable, str(Path(__file__).resolve()), "--library", str(args.library), "--rom", str(args.rom), "--capture", str(pitch), *flags]
        return json.loads(subprocess.check_output(command, text=True))
    low, normal, high = [sample(pitch) for pitch in (0.5, 1.0, 2.0)]
    assert min(value["energy"] for value in (low, normal, high)) > 1, "pitched SFX must be audible"
    assert 1.9 < normal["peak"] / low["peak"] < 2.1, "half pitch must halve actual audio frequency"
    assert 1.9 < high["peak"] / normal["peak"] < 2.1, "double pitch must double actual audio frequency"
    assert sample(1.0, "--legacy")["hash"] == normal["hash"], "legacy playback must be bit-identical to explicit pitch 1.0"
    assert sample(2.0, "--positioned")["hash"] == high["hash"], "positioned playback must honor pitch too"
    for invalid in (0.0, -1.0, float("nan"), float("inf")):
        assert sample(invalid)["hash"] == normal["hash"], "invalid pitch must safely use default 1.0"
    print(f"Native sound pitch: 9 checks passed; measured peaks {low['peak']:.1f}, {normal['peak']:.1f}, {high['peak']:.1f} Hz")

if __name__ == "__main__":
    main()
