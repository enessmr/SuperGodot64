extends Node3D
## Run particle_gallery.tscn for a looping, ROM-independent effects preview.
## -- --capture=/tmp/particles.png saves the first burst and exits.
const FX = preload("res://assets/particles/sm64_particle_system.gd")
const EXAMPLES := [
	["Running dust", FX.Flag.DUST], ["Wall stars", FX.Flag.VERTICAL_STAR],
	["Pound stars", FX.Flag.HORIZONTAL_STAR], ["Sparkles", FX.Flag.SPARKLES],
	["Bubbles", FX.Flag.BUBBLE], ["Water splash", FX.Flag.WATER_SPLASH],
	["Idle ripples", FX.Flag.IDLE_WATER_WAVE], ["Plunge bubbles", FX.Flag.PLUNGE_BUBBLE],
	["Swimming wake", FX.Flag.WAVE_TRAIL], ["Burning Mario", FX.Flag.FIRE],
	["Shallow wave", FX.Flag.SHALLOW_WATER_WAVE], ["Shallow splash", FX.Flag.SHALLOW_WATER_SPLASH],
	["Tree leaves", FX.Flag.LEAF], ["Snow", FX.Flag.SNOW], ["Cold breath", FX.Flag.BREATH],
	["Sand dust", FX.Flag.DIRT], ["Pound mist", FX.Flag.MIST_CIRCLE], ["Punch triangles", FX.Flag.TRIANGLE],
	["Fuse smoke", 0], ["Explosion", 0], ["Water bomb", 0], ["Rare fish", 0],
	["Tree snow", 0], ["Burn smoke", 0],
]
var systems: Array[SM64ParticleSystem] = []
var origins: Array[Vector3] = []
var _accumulator := 0.0
var _tick := 0
var _capture := ""

func water_level_at(_at: Vector3) -> float:
	return 0.0

func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("17202c"))
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 20
	camera.position = Vector3(10, 20, 29)
	add_child(camera)
	camera.look_at(Vector3(10, 0, 7))
	camera.current = true
	for i in EXAMPLES.size():
		var origin := Vector3((i % 6) * 4, 0, (i / 6) * 4)
		origins.append(origin)
		var fx := FX.new()
		fx.water_provider = self
		add_child(fx)
		systems.append(fx)
		var tile := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(3.85, 3.85)
		tile.mesh = plane
		tile.position = origin - Vector3(0, 0.04, 0)
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color("23354a") if i % 2 == 0 else Color("293d52")
		tile.material_override = material
		add_child(tile)
		var label := Label3D.new()
		label.text = EXAMPLES[i][0]
		label.font_size = 32
		label.pixel_size = 0.012
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.position = origin + Vector3(0, 0.1, 1.65)
		add_child(label)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="): _capture = arg.trim_prefix("--capture=")

func _physics_process(delta: float) -> void:
	_accumulator += delta
	while _accumulator >= 1.0 / 30:
		_accumulator -= 1.0 / 30
		for i in systems.size():
			var fx := systems[i]
			var flag: int = EXAMPLES[i][1]
			var origin := origins[i]
			var phase := _tick % 75
			var sustained := flag in [FX.Flag.FIRE, FX.Flag.IDLE_WATER_WAVE, FX.Flag.WAVE_TRAIL]
			fx.tick(flag if sustained else 0, origin, 0)
			if phase == 0 or flag == FX.Flag.SPARKLES and phase % 4 == 0 or flag == FX.Flag.DUST and phase % 3 == 0:
				fx.emit_flags(flag, origin, 0)
			if phase == 0:
				match i:
					4: fx._spawn_bubble(origin - Vector3.UP * 0.2)
					12: fx.emit_tree_leaf(origin + Vector3.UP * 1.2, false, true)
					18: fx.emit_fuse_smoke(origin + Vector3.UP * 0.6)
					19: fx.emit_explosion(origin)
					20: fx.emit_water_bomb(origin)
					21: fx._spawn_fish(origin)
					22: fx.emit_tree_leaf(origin + Vector3.UP * 1.2, true, true)
					23: fx.emit_burn_smoke(origin, 0)
		_tick += 1
		if _tick == 5 and not _capture.is_empty():
			set_physics_process(false)
			_capture_frame.call_deferred()

func _capture_frame() -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_capture)
	get_tree().quit()
