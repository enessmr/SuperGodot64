extends Node3D
const Flag = preload("res://assets/castle_flag.gd")
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _ready() -> void:
	SM64RNG.reset(0)
	var saved := SM64RNG.capture_state()
	var expected := int(SM64RNG.random_float() * 28)
	SM64RNG.restore_state(saved)
	var flag := Flag.new()
	add_child(flag)
	flag.set_process(false)
	flag.set_physics_process(false)
	check(flag.frame == expected and SM64RNG.calls == 1, "native initialization consumes one RNG draw for its starting frame")
	check(flag.actor.joints.size() == 6 and flag.actor.meshes.size() == 5, "original six-joint flag and five mesh segments load")
	check(flag.actor.data.frames == 29 and flag.actor.data.loop, "native waving animation loops over 29 frames")
	check(flag.actor.scale.is_equal_approx(Vector3.ONE * 0.375), "GEO_SCALE is 0.375")
	flag.frame = 28
	flag._tick()
	check(flag.previous_frame == 28 and flag.frame == 0, "animation wraps from frame 28 to zero")
	flag.actor.pose_between(28, 0, 0.5)
	var blend: Transform3D = flag.actor.joints[1].transform
	flag.actor.pose_between(28, 0, 0.0)
	var before: Transform3D = flag.actor.joints[1].transform
	flag.actor.pose_between(28, 0, 1.0)
	check(blend.is_finite() and not before.is_equal_approx(flag.actor.joints[1].transform), "Render96 interpolation blends distinct poses across the loop seam")
	var mario := LibSM64Mario.new()
	add_child(mario)
	mario.set_physics_process(false)
	flag.mario = mario
	mario.play_mode = LibSM64Mario.PlayMode.PAUSED
	flag._tick()
	check(flag.frame == 0 and flag.previous_frame == 0, "flag stops during a real game pause")
	mario.play_mode = LibSM64Mario.PlayMode.DIALOG
	flag._tick()
	check(flag.frame == 1 and flag.previous_frame == 0, "flag keeps waving while Mario is locked in dialog")
	check(flag.process_mode == Node.PROCESS_MODE_ALWAYS, "flag keeps processing while the scene tree is paused")
	var course := preload("res://assets/castle_course.tscn").instantiate()
	add_child(course)
	var flags := course.find_children("0x37_Castle_Flag*", "Node3D", true, false)
	check(flags.size() == 4, "castle model contains all four native placements")
	for item in flags:
		check(item.get_script() == Flag and item.native_units, "castle placement runs flag behavior in native units")
		check(item.actor.global_basis.get_scale().is_equal_approx(Vector3.ONE * 0.375), "castle scaling preserves correct rendered flag size")
	print("Castle flag: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
