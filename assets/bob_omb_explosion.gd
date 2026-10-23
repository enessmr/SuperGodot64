class_name BobOmbExplosion
extends Node3D
## bhvExplosion: two damage wedges, a 150-unit hitbox, ten 30 Hz frames.

@export var interpolate := true
var _scale_previous := Vector3.ONE
var _scale_current := Vector3.ONE
var _alpha_previous := 1.0
var _alpha_current := 1.0
const STEP := 1.0 / 30.0
var mario: LibSM64Mario
var _timer := 0
var _accumulator := 0.0
var _damaged := false
var _base_scale := Vector3.ONE
var _material: StandardMaterial3D
@onready var visual: MeshInstance3D = $Visual

func set_mario(value: LibSM64Mario) -> void:
	mario = value

func _ready() -> void:
	add_to_group("enemy_explosions")
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 256.0 / LibSM64.scale_factor
	visual.mesh = quad
	_base_scale = scale
	PhysicsInterpolationSetting.apply_to(visual, false)
	_scale_previous = visual.scale
	_scale_current = visual.scale
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_material.billboard_keep_scale = true
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.albedo_texture = load("res://assets/textures/explosion/explosion_0.rgba16.png")
	visual.material_override = _material
	_alpha_previous = _material.albedo_color.a
	_alpha_current = _alpha_previous
	visual.position.y = 100.0 / LibSM64.scale_factor
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound(LibSM64.SOUND_GENERAL2_BOBOMB_EXPLOSION, global_position)

func _physics_process(delta: float) -> void:
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP and not is_queued_for_deletion():
		_accumulator -= STEP
		_check_damage()
		var frame: int = [0, 0, 1, 1, 2, 3, 4, 5, 6][mini(_timer, 8)]
		_material.albedo_texture = load("res://assets/textures/explosion/explosion_%d.rgba16.png" % frame)
		_scale_previous = _scale_current
		_alpha_previous = _alpha_current
		_scale_current = _base_scale * (1.0 + float(_timer) / 9.0)
		_alpha_current = float(255 - 14 * (_timer + 1)) / 255.0
		_render_visual(1.0)
		if _timer == 9:
			var particles := SM64ParticleSystem.for_node(self)
			if particles:
				particles.emit_explosion_aftermath(global_position)
			queue_free()
		_timer += 1

func _process(_delta: float) -> void:
	var alpha := clampf((_accumulator + Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second) / STEP, 0.0, 1.0) if interpolate else 1.0
	_render_visual(alpha)

func _render_visual(alpha: float) -> void:
	visual.scale = _scale_previous.lerp(_scale_current, alpha)
	_material.albedo_color.a = lerpf(_alpha_previous, _alpha_current, alpha)

func _check_damage() -> void:
	if _damaged or not is_instance_valid(mario) or mario.id < 0:
		return
	var offset := mario.global_position - global_position
	if Vector2(offset.x, offset.z).length() < (150.0 + 37.0) / LibSM64.scale_factor and offset.y >= -(150.0 + 160.0) / LibSM64.scale_factor and offset.y <= 0.0:
		if (int(mario.action) & (LibSM64.ACT_FLAG_INVULNERABLE | LibSM64.ACT_FLAG_INTANGIBLE)) == 0:
			mario.take_damage(2, 0, global_position)
			_damaged = true
