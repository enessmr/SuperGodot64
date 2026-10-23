extends Node3D

const STAR = preload("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn")
var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		push_error("Run with isolated XDG_DATA_HOME under /tmp to protect player saves.")
		get_tree().quit(1)
		return
	SaveManager.delete_file("c")
	SaveManager.delete_file("d")
	check(SaveManager.select_file("c"), "select a new file")
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native library starts")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(80, 1, 80)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	var mario := LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.create()
	check(mario.id >= 0, "Mario created")
	# The HUD can attach after Mario has already emitted his initial load event.
	var hud = preload("res://assets/power_meter/hud_healthbar.tscn").instantiate()
	hud._mario = mario
	add_child(hud)
	check(hud.get_node("%Counter1S").animation == hud.DIGIT_ANIMATIONS[0], "late HUD attachment renders current star total")
	var loaded_counts: Array[int] = []
	mario.stars_loaded.connect(func(): loaded_counts.append(mario.stars_collected))
	mario.load_star_count(123)
	check(loaded_counts == [123], "star loading signal observes the updated total")
	check(hud.get_node("%Counter1S").animation == hud.DIGIT_ANIMATIONS[3] and hud.get_node("%Counter2S").animation == hud.DIGIT_ANIMATIONS[2] and hud.get_node("%Counter3S").animation == hud.DIGIT_ANIMATIONS[1], "star loading signal refreshes every HUD digit")
	mario.load_star_count(0)
	CustomGlobals.course_number = 1
	var star = STAR.instantiate()
	star.display_star = true
	star.star_id = 2
	var particles := GPUParticles3D.new()
	particles.name = "Sparkles"
	star.add_child(particles)
	particles.owner = star
	particles.unique_name_in_owner = true
	add_child(star)
	star.display_star = false
	star._spawned = true
	mario.coin_count = 87
	star._try_collect(mario)
	check(SaveManager.active_save.course_coin_scores[1] == 87 and not SaveManager.file_exists("c"), "real star pickup stages the course coin high score")
	check(SaveManager.is_star_collected("c", 1, 2) and not SaveManager.file_exists("c"), "real star pickup stages progress without writing before confirmation")
	check(mario.stars_collected == 1 and SaveManager.active_save.stars == 1, "HUD and active save match")
	star._try_collect(mario)
	mario._get_power_star(2)
	check(SaveManager.active_save.stars == 1 and mario.stars_collected == 1, "repeat pickups do not duplicate staged progress")
	CustomGlobals.course_number = 2
	mario._get_power_star(2)
	check(SaveManager.is_star_collected("c", 2, 2) and mario.stars_collected == 2, "same star ID in another course counts separately")
	check(SaveManager.commit_pending_save(), "save confirmation commits staged star data")
	check(SaveManager.select_file("d"), "switch file")
	mario._get_power_star(3)
	check(SaveManager.active_save.stars == 1 and not SaveManager.file_exists("d") and SaveManager.load_file("c").stars == 2, "collection stages only selected slot")
	SaveManager.commit_pending_save()
	SaveManager.active_save.clear()
	check(SaveManager.select_file("c"), "reload file from disk")
	mario.create()
	check(mario.stars_collected == 2, "new Mario restores total after scene change/reload")
	check(loaded_counts.back() == 2 and hud.get_node("%Counter1S").animation == hud.DIGIT_ANIMATIONS[2], "saved star reload emits loading signal and updates HUD")
	SaveManager.active_save.clear()
	mario.stars_collected = 0
	mario.create()
	check(mario.stars_collected == 2 and SaveManager.active_save.stars == 2, "direct level launch loads existing active file without file select")
	var interface := Node.new()
	add_child(interface)
	var late_hud = preload("res://assets/power_meter/hud_healthbar.tscn").instantiate()
	interface.add_child(late_hud)
	check(late_hud._mario == null, "castle-style HUD starts before Mario is assigned")
	late_hud._mario = mario
	check(late_hud.get_node("%Counter1S").animation == late_hud.DIGIT_ANIMATIONS[2] and mario.stars_loaded.is_connected(late_hud._render_stars), "assigning Mario after HUD ready connects signals and immediately renders saved count")
	mario.load_star_count(1)
	check(late_hud.get_node("%Counter1S").animation == late_hud.DIGIT_ANIMATIONS[1], "late-bound HUD receives subsequent star loading events")
	late_hud._find_mario()
	check(mario.stars_changed.is_connected(late_hud._render_stars), "repeated HUD binding keeps a single signal connection")
	interface.queue_free()
	check(SaveManager.save_file("d", {"empty": false, "stars": 7, "course_stars": {1: [1, 2]}, "castle_key": true}), "legacy save written")
	check(SaveManager.set_star_collected("d", 1, 3), "legacy star saved")
	check(SaveManager.load_file("d").stars == 8 and SaveManager.load_file("d").castle_key, "legacy total and unrelated progress preserved")
	star.queue_free()
	hud.queue_free()
	mario.delete()
	mario.queue_free()
	await get_tree().process_frame
	print("Star saves: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
