# Battlefield checkerboard elevators

`models/elevators.tscn` contains two AnimatableBody3D platforms driven by
`assets/elevator_cycle.gd`, without Path3D or AnimationPlayer nodes. The visual
mesh and both collision worlds follow the same body transform.

The simulation root opts out of built-in interpolation because its Model child
already interpolates native poses explicitly. Doors use the same safe transform
interpolation helper. Elevator loop audio now uses a persistent, positioned
source per platform rather than sharing the global sound source.

The battlefield tilting bridge also refreshes `SOUND_ENV_BOAT_ROCKING1` at 30 Hz
while its angular speed exceeds ten native angle units per tick, matching
`seesaw_platform.inc.c`'s sound condition. The existing adapted spring motion is
unchanged. Each bridge has its own persistent sound source, and the threshold,
resting silence, and real movement are covered by the tilting-platform test.

Motion comes from `src/game/behaviors/checkerboard_platform.inc.c` in the SM64
decomp. The battlefield uses group parameters 0 and 40: platforms spawn 400 N64
units apart vertically and at forward offsets -145 and +145. The original
platform scale is (0.7, 1.5, 0.7).

At 30 Hz, opposite initial actions move vertically by 10 units per frame. The
`oTimer > 40` condition includes the transition frame, producing 42 movement
frames. Half-turns advance 512 angle units for 64 frames, with sine/cosine
movement at 7 units per frame. The port retains action transitions, pitch
masking, and timer resets from the decomp's behavior interpreter.

World movement follows the authored elevator group's yaw. Mesh dimensions are
baked into the hidden native surface, since libsm64 surface transforms carry
position and rotation but no scale. Both native and Godot surface transforms
are updated before Mario's tick.

The Model child interpolates previous/current decomp poses each render frame,
using the behavior accumulator plus Godot's physics fraction, matching Mario's
interpolation timing. It disables Godot interpolation on the visual to avoid
blending twice. Collision continues to use the current simulation pose. Call
`reset_visual_interpolation()` after externally teleporting a platform.

`tests/elevator_regression.tscn` verifies timing, arc motion, complete cycles,
rotated-parent placement, and native Mario riding the rising elevator.

## Movement sound

The native 30 Hz checkerboard cycle refreshes `SOUND_ENV_ELEVATOR4` while Mario
is within 1000 SM64 units, matching the original behavior's proximity gate.
The shared environment source keeps the continuous loop alive instead of
restarting it with a different positional source every frame. Requests stop
outside that range or when gameplay pauses; the native mixer expires the loop.
Each platform exposes `movement_sound_enabled` to disable its audio.
