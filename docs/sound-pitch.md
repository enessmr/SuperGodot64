# Sound effect pitch

Both Godot sound methods accept an optional pitch multiplier:

```gdscript
LibSM64.play_sound(LibSM64.SOUND_GENERAL_COIN, global_position)       # pitch 1.0
LibSM64.play_sound(LibSM64.SOUND_GENERAL_COIN, global_position, 0.75)
LibSM64.play_sound_global(LibSM64.SOUND_MENU_CAMERA_BUZZ)             # pitch 1.0
LibSM64.play_sound_global(LibSM64.SOUND_MENU_CAMERA_BUZZ, 2.0)
```

Positioned sounds also accept an optional fourth argument, `source_id`. Pass
`get_instance_id()` for an object's recurring sounds. The mixer identifies a
source by its persistent position pointer, as in the decomp's
`cur_obj_play_sound_1`. A lit Bob-omb must refresh that same source every native
tick, not allocate new sources that restart/overlap the fuse sound. Distinct
objects retain separate sources and update their camera-relative positions.
Omitting the ID preserves one-shot playback. Sources use a bounded 1024-entry
pool; recycling a slot stops its previous sounds before reusing its position.

`scripts/native/libsm64-sound-sources.patch` and
`scripts/native/libsm64-godot-sound-sources.patch` persist the native/binding
changes; the camera/audio build script applies them. Restart Godot after
rebuilding. `tests/fuse_sound_regression.tscn` verifies that a repeatedly refreshed
object source produces exactly the original stable-source fuse PCM.

`1.0` preserves the original sound, `0.5` lowers it one octave, and `2.0` raises
it one octave. Pitch changes playback rate and duration. Each sound request and
active sound-bank entry carries its own multiplier; the mixer multiplies the
original SFX frequency by it. Music and other sounds are unaffected. Non-finite
or non-positive values safely fall back to `1.0`.

The original C functions remain ABI-compatible. New C callers can use
`sm64_play_sound_with_pitch(sound_bits, position, pitch)` and
`sm64_play_sound_global_with_pitch(sound_bits, pitch)`. Original gameplay sound
calls always enqueue pitch `1.0`. Godot's existing two-argument sound notification
callback keeps its existing signature; the pitch multiplier applies to native
mixed audio.

Build using `scripts/native/build_libsm64_camera_audio.py`, which installs the
Linux runtime plus debug/release Godot bindings and preserves the other native
patches. Restart Godot/game processes to load the rebuilt libraries.

Validation:

```sh
python3 scripts/native/tests/sound_pitch_regression.py
# Actual mixed audio: approximately 110 / 219 / 440 Hz at 0.5 / 1.0 / 2.0.
godot --headless --path . res://tests/sound_pitch_regression.tscn
```

The Python check uses NumPy and runs captures in separate processes. It checks
frequency changes, positioned/global playback, exact legacy/default equivalence,
and invalid pitch handling. The Godot check verifies optional argument metadata,
backward-compatible call forms and audible output through the binding.

## Godot audio buffering

The Godot player keeps the native mixer at 30 Hz and 32 kHz stereo. It primes
three mixer blocks on each new playback (about 100 ms), checks ring-buffer space
before synthesis, and limits recovery after a long main-thread stall to four
blocks per frame. Synthesized PCM is never intentionally discarded. A 250 ms
buffer provides headroom; it is not filled to capacity during normal playback.
Queue arguments to `LibSM64.audio_tick` count stereo frames, matching the native
API. PCM conversion uses 32768 so full-scale negative samples stay within -1.

The build script applies `libsm64-godot-audio-buffering.patch` after the camera
and pitch patches, preserving these fixes on future rebuilds. Linux debug and
release bindings are built together. Restart the editor and game after rebuilding.

`res://tests/audio_stream_regression.tscn` checks actual generator startup,
steady playback, a 50 ms stall, recovery from a 250 ms stall, stop/play reprime,
and native stereo PCM. Long stalls beyond the queued audio can still cause an
underrun; recovery does not accumulate seconds of delayed sound.

## Positioned sound volume

`LibSM64.play_sound(bits, world_position, pitch)` converts the supplied Godot
world position into the active root viewport camera's local space before passing
it to SM64's mixer. The mixer expects camera-relative positions; passing level
coordinates directly made manually triggered sounds fade according to distance
from the level origin. Position and rotation now affect panning and attenuation
relative to the actual camera, including first person and authored cutscenes.
Without an active 3D camera, the previous origin-based behavior is retained.
`play_sound_global` is unchanged and remains centered without distance loss.

The binding fix is preserved in `libsm64-godot-positioned-audio.patch` and the
build profile includes the camera/scene-tree classes used to obtain the listener.
Run `python3 scripts/native/tests/positioned_sound_regression.py --godot godot`
to compare actual mixed PCM across translated/rotated views, panning, distance
attenuation, and the original quiet-sound case.
