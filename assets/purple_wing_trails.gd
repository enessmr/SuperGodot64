extends Node3D
## Red Star palm ribbons. Native render anchors follow the actual glove joints.

var mario: LibSM64Mario
var trails: Array[Trail3D] = []
var _last_positions := PackedVector3Array()

func _ready() -> void:
	name = "PurpleWingTrails"
	process_priority = 110
	var material := ShaderMaterial.new()
	material.shader = preload("res://assets/purple_wing_trail.gdshader")
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 0.05, 0.05, 0.8))
	fade.set_color(1, Color(1, 0, 0, 0))
	for hand in ["LeftPalm", "RightPalm"]:
		var trail := Trail3D.new()
		trail.name = hand
		trail.top_level = true
		trail.emitting = false
		trail.width = 0.32
		trail.limit_mode = Trail3D.LIMIT_MODE_LIFETIME
		trail.lifetime = 0.1
		trail.min_section_length = 0.015
		trail.mesh_alignment = LineBase3D.MESH_ALIGNMENT_BILLBOARD
		trail.material_mode = LineBase3D.MATERIAL_MODE_CUSTOM
		trail.material = material
		trail.color_gradient = fade
		trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(trail)
		trails.append(trail)

func clear_trails() -> void:
	for trail in trails:
		trail.emitting = false
		trail.clear()
	_last_positions.clear()

func _process(_delta: float) -> void:
	if not is_instance_valid(mario) or mario.id < 0 or not mario.has_purple_wing_cap() \
			or mario.is_collecting_star() or is_instance_valid(mario.external_motion_controller):
		clear_trails()
		return
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		for trail in trails:
			trail.emitting = false
		return
	var palms := mario.rendered_palm_positions()
	if palms.size() != 2:
		clear_trails()
		return
	var flying := mario.is_purple_flying()
	for i in 2:
		var trail := trails[i]
		if _last_positions.size() == 2 and palms[i].distance_to(_last_positions[i]) > 8.0:
			trail.clear()
		trail.global_position = palms[i]
		var lifetime := 0.65 if flying else 0.1
		var width := 0.5 if flying else 0.22
		if not is_equal_approx(trail.lifetime, lifetime):
			trail.lifetime = lifetime
		if not is_equal_approx(trail.width, width):
			trail.width = width
		if not trail.emitting:
			trail.emitting = true
	_last_positions = palms
