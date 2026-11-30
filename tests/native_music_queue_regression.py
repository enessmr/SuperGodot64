"""Exercise full native music queues using real mixed PCM."""
import ctypes as ct
from pathlib import Path

root = Path(__file__).resolve().parents[1]
lib = ct.CDLL(str(root / 'addons/libsm64_godot/extension/bin/libsm64.so'))
rom = (ct.c_uint8 * 8388608).from_buffer_copy((root / 'Super Mario 64 (USA).z64').read_bytes())
texture = (ct.c_uint8 * (704 * 64 * 4))()
lib.sm64_global_init(rom, texture)
lib.sm64_audio_init(rom)
lib.sm64_get_current_background_music.restype = ct.c_uint16
buffer = (ct.c_int16 * (544 * 4))()


def mix(ticks):
    energy = 0
    for tick in range(ticks):
        count = lib.sm64_audio_tick(0, 2200, buffer)
        if tick >= ticks - 5:
            energy += sum(abs(x) for x in buffer[:count * 4])
    return energy


try:
    for index, sequence in enumerate(range(3, 9)):
        lib.sm64_play_music(0, ((index + 1) << 8) | sequence, 0)
    assert (lib.sm64_get_current_background_music() & 255) == 8
    assert mix(20) > 0
    lib.sm64_fadeout_background_music(8, 1)
    assert mix(90) == 0
    lib.sm64_play_music(0, (6 << 8) | 8, 0)
    assert mix(20) > 0, 'full queue prevents an existing sequence from restarting'
    lib.sm64_stop_background_music(35)  # Missing entry in a full six-item queue.
    for expected in reversed(range(3, 9)):
        assert (lib.sm64_get_current_background_music() & 255) == expected
        lib.sm64_stop_background_music(expected)
    assert lib.sm64_get_current_background_music() == 0xFFFF
    print('NATIVE MUSIC QUEUE: full-queue restart and safe removal passed')
finally:
    lib.sm64_global_terminate()
