extends Node
var failures := 0
func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		push_error("Run with isolated XDG_DATA_HOME under /tmp to protect player saves.")
		get_tree().quit(1)
		return
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	SaveManager.select_file("a")
	var level: Node3D = load("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn").instantiate()
	get_tree().root.add_child(level)
	get_tree().current_scene = level
	await get_tree().physics_frame
	await get_tree().physics_frame
	var chomp: ChainChomp3D = level.get_node("Objects/0x66_Chain_Chomp/ChainChomp3D")
	var mario: LibSM64Mario = level.get_node("LibSM64Mario")
	chomp.set_physics_process(false)
	chomp.post.set_physics_process(false)
	mario.set_physics_process(false)
	mario.set_process(false)
	mario.teleport(Vector3(-22, 8, 7))
	mario.action = LibSM64.ACT_JUMP
	var rig := mario.get_node("CameraRig")
	rig._initialize_native()
	var saved_eye: Vector3 = rig.camera.global_position
	check(get_tree().get_nodes_in_group("poundable_poles").size() == 5, "Level contains four coin posts and one Chomp post")
	check(chomp.gate == level.get_node("CCGate"), "Chomp binds the level gate")
	for i in range(3):
		chomp.post.pound()
		for j in range(3):
			chomp.post.advance_sink()
	for i in 5: chomp._tick()
	check(not chomp._cutscene_started and mario.play_mode == LibSM64Mario.PlayMode.NORMAL, "release waits for a cutscene-friendly Mario action")
	mario.action = LibSM64.ACT_IDLE
	# Patrol/lunge turns can leave yaw outside [-PI,PI]. Facing Mario
	# at an equivalent angle must still satisfy the release wait.
	var toward: Vector3 = mario._mario_interpolator.mario_state_current.position - chomp.global_position
	var turns := -3.0 if "--negative-yaw" in OS.get_cmdline_user_args() else 3.0
	chomp.yaw = atan2(toward.x,toward.z) + TAU * turns + PI / 2.0
	for i in 20:
		chomp._tick()
		if chomp._cutscene_started: break
	check(chomp._cutscene_started and rig._locked, "buried post starts the Chain Chomp camera cutscene")
	check(mario.play_mode == LibSM64Mario.PlayMode.DIALOG and mario.action == LibSM64.ACT_WAITING_FOR_DIALOG, "cutscene owns Mario using the native dialog pose")
	var held_position: Vector3 = mario._mario_interpolator.mario_state_current.position
	Input.action_press(mario.mario_inputs_stick_up)
	for i in 20: chomp._tick()
	Input.action_release(mario.mario_inputs_stick_up)
	chomp._release_cutscene._process(0)
	check(rig.camera.global_position.is_equal_approx(saved_eye), "star-spawn camera keeps its original eye position")
	check(chomp._release_cutscene._focus.distance_to(chomp.global_position + Vector3.UP * 3.2) < chomp._release_cutscene._saved_focus.distance_to(chomp.global_position + Vector3.UP * 3.2), "camera focus approaches Chain Chomp's hitbox top")
	check(mario._mario_interpolator.mario_state_current.position.is_equal_approx(held_position), "Mario cannot move during the release cutscene")
	check(mario.anim_id == LibSM64.MARIO_ANIM_FIRST_PERSON, "Mario renders the native stationary dialog animation")
	for i in range(1200):
		chomp._tick()
		if chomp.state == ChainChomp3D.State.DONE:
			break
	check(chomp.bounces == 4, "released Chomp performs all four jumps after an unwrapped starting yaw")
	check(chomp.gate.broken, "Chomp breaks the actual level gate")
	check(chomp.state == ChainChomp3D.State.DONE, "Actual terrain allows Chomp's escape")
	check(chomp._release_cutscene.returning, "escape landing begins the fifteen-tick return shot")
	for i in 15: chomp._tick()
	check(not chomp._release_cutscene.active and not rig._locked, "return shot releases the camera")
	check(mario.play_mode == LibSM64Mario.PlayMode.NORMAL and mario.action == LibSM64.ACT_IDLE, "cutscene returns control to Mario")
	check(rig.camera.global_position.is_equal_approx(saved_eye), "Lakitu resumes from the saved camera position")
	var center: Vector3 = chomp.gate.global_position + Vector3.UP * 3.0
	var normal: Vector3 = chomp.gate.global_basis.z.normalized()
	var query := PhysicsRayQueryParameters3D.create(center - normal, center + normal, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	check(PhysicsSpaceQuery3D.intersect_ray(level, query).is_empty(), "Broken gate leaves a clear passage through actual level collision")
	var interrupted := preload("res://assets/chain_chomp_cutscene.gd").new()
	level.add_child(interrupted)
	check(interrupted.begin(chomp,mario), "a later object cutscene can acquire the restored camera")
	var competing := preload("res://assets/chain_chomp_cutscene.gd").new()
	level.add_child(competing)
	check(not competing.begin(chomp,mario), "a second object cannot steal an active cutscene")
	competing.free()
	check(rig._locked and mario.play_mode == LibSM64Mario.PlayMode.DIALOG, "rejected cutscene leaves its owner's control intact")
	interrupted.free()
	check(not rig._locked and mario.play_mode == LibSM64Mario.PlayMode.NORMAL and get_tree().get_first_node_in_group("sm64_object_cutscene") == null, "deleting a cutscene safely releases Mario and camera ownership")
	var star := level.get_node("ChainChompStar") as PowerStar3D
	check(star._spawned and not star._star_spawn_active and star.area_3d.monitoring, "caged star is collectible without a spawn animation")
	mario.teleport(star.global_position)
	mario.action = LibSM64.ACT_IDLE
	star._physics_process(0)
	check(star._is_collected and mario.is_collecting_star() and not star.no_exit, "touching the freed caged star starts the native mission-star collection")
	check(SaveManager.is_star_collected("a", 1, 6), "caged star records Behind Chain Chomp's Gate as mission six")
	print("Chain Chomp level/cutscene regression: 24 checks, %d failures; state=%d, position=%s" % [failures, chomp.state, chomp.global_position])
	get_tree().quit(1 if failures else 0)
