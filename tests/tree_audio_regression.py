"""Mix the bundled native tree SFX repeatedly without an audio device.

Run from the project: python3 tests/tree_audio_regression.py
"""
import ctypes
from pathlib import Path


def main():
    root = Path(__file__).resolve().parents[1]
    library = root / "addons/libsm64_godot/extension/bin/libsm64.so"
    lib = ctypes.CDLL(str(library))
    rom_data = (root / "Super Mario 64 (USA).z64").read_bytes()
    rom = (ctypes.c_uint8 * len(rom_data)).from_buffer_copy(rom_data)
    lib.sm64_audio_init.argtypes = [ctypes.c_void_p]
    lib.sm64_audio_tick.argtypes = [ctypes.c_uint32, ctypes.c_uint32, ctypes.c_void_p]
    lib.sm64_audio_tick.restype = ctypes.c_uint32
    lib.sm64_play_sound_global.argtypes = [ctypes.c_uint32]
    lib.sm64_audio_init(rom)
    # Two 544-sample stereo buffers per native audio tick.
    buffer = (ctypes.c_int16 * 2176)()

    def mix():
        count = lib.sm64_audio_tick(0, 1100, buffer)
        return sum(abs(value) for value in buffer[:4 * count])

    sounds = (
        ("climb", 0x043A8081, False),
        ("slide", 0x14128001, True),
        ("grab", 0x2408C081, False),
    )
    for name, sound, continuous in sounds:
        for trial in range(5):
            # Let the preceding sample/reverb finish, then confirm silence.
            for _ in range(90):
                mix()
            assert mix() == 0, f"{name}: previous sound has not finished"
            lib.sm64_play_sound_global(sound)
            energy = 0
            for _ in range(25):
                if continuous:
                    lib.sm64_play_sound_global(sound)
                energy += mix()
            assert energy > 0, f"{name}: silent playback on repetition {trial + 1}"
            print(f"PASS: {name} playback {trial + 1} produces native audio")
    print("TREE AUDIO: 15 repeated playback checks passed")


if __name__ == "__main__":
    main()
