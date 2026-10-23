extends Node3D
var checks := 0
var failures := 0
var mario: LibSM64Mario

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	SaveManager.active_slot = "d"
	SaveManager.delete_file("d")
	SaveManager.select_file("d")
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "ROM initializes")
	var floor_mesh := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(200, 1, 200)
	floor_mesh.mesh = mesh
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var static_handler := LibSM64StaticSurfacesHandler.new()
	add_child(static_handler)
	static_handler.load_static_surfaces()
	var handler := LibSM64SurfaceObjectsHandler.new()
	add_child(handler)
	mario = LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	var camera := Camera3D.new()
	add_child(camera)
	camera.current = true
	mario.camera = camera
	mario.create()
	for i in 3:
		mario._tick()
	mario.action = LibSM64.ACT_IDLE
	var box := preload("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/WCBox.gd").new()
	box.mesh = BoxMesh.new()
	box.position = Vector3(5, 3, 0)
	add_child(box)
	box.set_physics_process(false)
	box.set_process(false)
	check(box._state == 1 and box.mesh == null, "unsaved cap switch gives an outline block")
	check(not box.is_in_group("libsm64_surface_objects"), "empty block is intangible")
	box._spawn_obj()
	check(not box._used, "empty block cannot dispense a cap")
	var cap_switch := CapSwitch3D.new()
	cap_switch.show_dialog = false
	cap_switch.mario = mario
	cap_switch.position.x = 20
	add_child(cap_switch)
	cap_switch.set_physics_process(false)
	check(cap_switch.visual.find_child("Mesh1_VC", true, false).visible and not cap_switch.visual.find_child("Mesh2_VC", true, false).visible, "switch selects only its authored color")
	check(is_equal_approx(cap_switch.top.position.y + cap_switch.top.mesh.size.y / 2.0, 2.475), "switch collision matches original 71-unit offset and half-scale top")
	check(cap_switch.press(), "switch saves its first press")
	check(box._state == 2 and box.mesh != null, "press makes matching block solid immediately")
	check(not SaveManager.cap_enabled(1) and not SaveManager.cap_enabled(2), "wing switch does not unlock other colors")
	for i in 6:
		cap_switch._tick()
	check(is_equal_approx(cap_switch.height_scale, 0.1) and cap_switch.state == 3, "switch compresses to native final height")
	check(not cap_switch.press(), "pressed switch cannot fire again")
	check(SaveManager.commit_pending_save(), "cap switch Yes commits progress")
	SaveManager.active_save = {}
	SaveManager.select_file("d")
	check(SaveManager.cap_enabled(0), "cap unlock survives save reload")
	var cannon := Cannon3D.new()
	cannon.mario = mario
	add_child(cannon)
	cannon.set_physics_process(false)
	cannon.set_process(false)
	check(cannon.state == Cannon3D.State.CLOSED, "cannon starts covered before buddy unlock")
	check(SaveManager.unlock_cannon(1), "cannon unlock persists")
	for frame in 145:
		cannon._tick()
	check(cannon.state in [Cannon3D.State.IDLE, Cannon3D.State.RISE], "lid runs native delay and opening sequence")
	if cannon.state == Cannon3D.State.IDLE:
		cannon.enter(mario)
	for frame in 125:
		if cannon.state == Cannon3D.State.AIM:
			break
		cannon._tick()
	check(cannon.state == Cannon3D.State.AIM and mario.play_mode == LibSM64Mario.PlayMode.PAUSED, "cannon rises and reaches player aiming mode")
	cannon.aim(Vector2(100, -100))
	check(cannon.pitch <= TAU * 0x38e3 / 65536.0 and absf(cannon.aim_offset) <= PI / 2, "aim respects decomp pitch and yaw limits")
	cannon.pitch = PI / 4
	cannon.aim_offset = 0
	cannon.yaw = PI / 2
	var direction := cannon.launch_direction()
	cannon.fire()
	check(mario.action == LibSM64.ACT_SHOT_FROM_CANNON and mario.play_mode == LibSM64Mario.PlayMode.NORMAL, "firing restores control into native cannon flight")
	check(mario.velocity.is_equal_approx(direction * 30), "cannon launch has native 100-unit velocity")
	var before: Vector3 = mario._mario_interpolator.mario_state_current.position
	mario._tick()
	var after: Vector3 = mario._mario_interpolator.mario_state_current.position
	check((after - before).dot(Vector3(direction.x, 0, direction.z)) > 0, "native flight follows the aimed direction")
	mario.teleport(Vector3(20, 0, 20))
	mario.action = LibSM64.ACT_IDLE
	var spawner := WaterBombSpawner3D.new()
	spawner.radius_parameter = 15
	spawner.position = Vector3(20, 4, 20)
	spawner.mario = mario
	add_child(spawner)
	spawner.set_physics_process(false)
	spawner._tick()
	check(spawner.bomb_active and is_instance_valid(spawner.spawned), "spawner creates a single targeted bomb")
	check(is_equal_approx(spawner.spawned.global_position.y, 24), "drop starts 2000 units above spawner")
	var bomb := spawner.spawned
	bomb.set_physics_process(false)
	bomb.global_position = Vector3(0, 4, 0)
	bomb._tick()
	check(bomb.state == WaterBomb3D.State.DROP and bomb.speed_y == -40, "falling bomb starts with native downward velocity")
	for frame in 300:
		bomb._tick()
		if bomb.state == WaterBomb3D.State.EXPLODE:
			break
	check(bomb.bounces == 3 and bomb.state == WaterBomb3D.State.EXPLODE, "squash and rebound burst on the third bounce")
	bomb._tick()
	check(not spawner.bomb_active, "burst releases spawner's active-bomb latch")
	var shot := WaterBomb3D.new()
	shot.state = WaterBomb3D.State.SHOT_FROM_CANNON
	shot.mario = mario
	shot.position = mario.global_position
	add_child(shot)
	shot.set_physics_process(false)
	var health := mario.health
	for frame in 102:
		shot._tick()
	check(mario.health == health, "cannon-fired water bombs are intangible")
	check(shot.is_queued_for_deletion(), "cannon water shot expires after 100 native frames")
	var water_cannon := WaterBombCannon3D.new()
	water_cannon.mario = mario
	water_cannon.position = mario.global_position
	add_child(water_cannon)
	water_cannon.set_physics_process(false)
	for frame in 10:
		water_cannon._tick()
	check(water_cannon.shots == 1, "active water cannon fires and recoils")
	var cannon_center := water_cannon.global_position
	mario.teleport(cannon_center + Vector3(1, 0, 0))
	water_cannon._tick()
	check(mario._mario_interpolator.mario_state_current.position.x > cannon_center.x + 1.0, "water cannon pushes Mario away using the native cylinder formula")
	var inactive := WaterBombCannon3D.new()
	inactive.inactive_variant = true
	inactive.mario = mario
	inactive.position = mario.global_position
	add_child(inactive)
	inactive.set_physics_process(false)
	for frame in 200:
		inactive._tick()
	check(inactive.shots == 0, "act-one cannon variant remains inactive as in decomp")
	mario.delete()
	print("Caps, water bombs and cannons: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
