"""Verify the Wing Cap M64 loops from LMMS bar 30 through its final tick."""

import ctypes as ct
from pathlib import Path
import sys


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts/native"))
from wing_cap_loop import LOOP_START_TICKS, prepare_wing_loop  # noqa: E402


source = (ROOT / "scripts/native/sequences/wing_cap_purple_comet.m64").read_bytes()
seqplayer = (ROOT / ".godot/native_build/libsm64-godot/extension/libsm64/src/decomp/audio/seqplayer.c").read_text()
assert "seqChannel->volumeScale = 0.0f; // 8-Bit Sine muted" not in seqplayer
assert "sm64_wing_marimba_instrument" not in seqplayer
assert "seqChannel == seqPlayer->channels[8]" in seqplayer
assert "layer->velocitySquare = 57.0f * 57.0f;" in seqplayer
sequence, patches = prepare_wing_loop(source)
original_ticks = 11709
loop_ticks = original_ticks - LOOP_START_TICKS
loop_header = len(source)
assert LOOP_START_TICKS == 5568  # Bar 30, beat 1, tick 0.
assert len(patches) == 11
assert list(patches) == list(range(2, 13))
assert sequence[:0x30] == source[:0x30]
assert sequence[0x30:0x32] == loop_header.to_bytes(2, "big")
assert sequence[loop_header:loop_header + 7] == source[:7]
assert sequence[loop_header + 44:loop_header + 47] == bytes(
    (0xFD, 0x80 | (loop_ticks >> 8), loop_ticks & 0xFF)
)
assert sequence[loop_header + 47:loop_header + 50] == bytes((0xFB,)) + loop_header.to_bytes(2, "big")

lib = ct.CDLL(str(ROOT / "addons/libsm64_godot/extension/bin/libsm64.so"))
lib.sm64_get_wing_cap_purple_comet_sequence.argtypes = [ct.POINTER(ct.c_size_t)]
lib.sm64_get_wing_cap_purple_comet_sequence.restype = ct.POINTER(ct.c_uint8)
size = ct.c_size_t()
pointer = lib.sm64_get_wing_cap_purple_comet_sequence(ct.byref(size))
embedded = ct.string_at(pointer, size.value)
assert len(embedded) == len(sequence)
assert embedded[:0x140].count(bytes((0xC6, 7, 0xC1, 0))) == 1
assert embedded[0x2F:0x32] == sequence[0x2F:0x32]
assert embedded[loop_header:loop_header + 50] == sequence[loop_header:loop_header + 50]

rom = (ct.c_uint8 * 8388608).from_buffer_copy((ROOT / "Super Mario 64 (USA).z64").read_bytes())
texture = (ct.c_uint8 * (704 * 64 * 4))()
lib.sm64_global_init(rom, texture)
lib.sm64_audio_init(rom)
lib.sm64_get_current_background_music.restype = ct.c_uint16
buffer = (ct.c_int16 * (544 * 4))()
try:
    lib.sm64_play_music(0, (4 << 8) | 0x25, 0)
    # 6,200 audio updates cross the ~100-second first-play ending.
    post_loop_energy = 0
    for tick in range(6400):
        frames = lib.sm64_audio_tick(0, 2200, buffer)
        if tick >= 6200:
            post_loop_energy += sum(abs(sample) for sample in buffer[:frames * 4])
    assert lib.sm64_get_current_background_music() == ((4 << 8) | 0x25)
    assert post_loop_energy > 100_000, "Wing Cap theme went silent after its first ending"
finally:
    lib.sm64_global_terminate()

print("WING CAP LOOP: bar 30 through final M64 tick, native playback continues")
