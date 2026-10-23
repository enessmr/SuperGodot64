# Door timing

Door behavior uses the original SM64 30 Hz clock. While Mario is controlled by
the door, his native ticks also advance the door. After his action ends, the door
continues on its own 30 Hz accumulator.

The visual door transforms interpolate between the previous and current native
poses on render frames, sharing Mario's interpolation fraction while he holds
the controller. Rendering never changes the simulation poses or collision clock.
The `interpolate` property can disable this smoothing.

The source references are `src/game/mario_actions_cutscene.c`,
`src/game/behaviors/door.inc.c`, `src/game/behaviors/star_door.inc.c`, and
`src/game/level_update.c` in the SM64 decomp.

Normal doors use the original 80-frame joint rotation curves and Mario's
60-frame pull / 50-frame push clips. Mario's position follows the horizontal
root translation from `assets/anims/anim_5F.inc.c` and `anim_60.inc.c`, relative
to his entry position. The native renderer advances animation frames once, so
the controller supplies the previous frame. Mario releases when the original
animation end test succeeds, separately from the door's near-end reset. The
close sound fires at door timer 70; collision returns at timer 79.

Warp doors trigger the transition at Mario timer 16 and change scenes after
the original 20-tick delay, at timer 36.

Star doors move for 17 ticks, wait for 32, then close for 17 ticks. Their close
sound occurs at timer 50 and collision returns at timer 67. Mario's phases use
the original increment-before-test timer: 14 stationary ticks, 20 approach
ticks, then 14 passage ticks, releasing at action timer 48. The approach path
is adapted to the Godot door geometry rather than reproducing the original
angled 150-unit target.

The Godot facing convention remains local -X, with equivalent signed yaw
values preserving the incoming rotation sign. The mirrored hinge and push
pose correction are retained.

Run `godot --headless --path /mnt/nvme/SuperGodot64 res://tests/door_regression.tscn`
to check timing alongside visibility, collision, hinge, facing, and native poses.
