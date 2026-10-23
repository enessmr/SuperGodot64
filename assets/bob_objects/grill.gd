extends "res://assets/sm64_object.gd"
## grill_door.inc.c: two original 320-unit leaves, rotated 0x100 for 64 ticks.
const SURFACE = preload("res://assets/bob_objects/surface.gd")
var pressed := false
var open_ticks := 0
var press_ticks := 0
var panels: Array[Node3D] = []
var collisions: Array[MeshInstance3D] = []
var handler: LibSM64SurfaceObjectsHandler
var switch_visual: Node3D
var switch_home := Vector3.ONE
func _ready() -> void:
	super._ready()
	handler = get_tree().current_scene.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
	for side in [1, -1]:
		var pivot := Node3D.new()
		pivot.position.x = side * 3.2
		pivot.rotation.y = PI if side > 0 else 0.0
		add_child(pivot)
		panels.append(pivot)
		var actor := preload("res://assets/bob_objects/actor.gd").new()
		pivot.add_child(actor)
		actor.load_bob_actor("bob_grill")
		collisions.append(SURFACE.collider(pivot, "grill", true))
		history.add_visual(actor)
	_bind.call_deferred()
func _bind() -> void:
	if is_instance_valid(handler) and LibSM64Global.mario_texture != null:
		for collider in collisions:
			handler.load_surface_object(collider)
	if is_instance_valid(switch_visual):
		switch_home = switch_visual.scale
func _tick() -> void:
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	var offset := mario_position() - Vector3(36.82, 0, -22.83)
	if not pressed and Vector2(offset.x, offset.z).length() < 1.275 and offset.y >= 0.0 and offset.y < 1.0 and (int(mario.action) & LibSM64.ACT_FLAG_AIR) == 0:
		activate()
	if pressed:
		press_ticks += 1
		if is_instance_valid(switch_visual):
			switch_visual.scale.y = switch_home.y * lerpf(1.0, 0.2 / 1.5, minf(press_ticks / 3.0, 1.0))
		if press_ticks == 3:
			sound(LibSM64.SOUND_GENERAL2_PURPLE_SWITCH)
			sound(LibSM64.SOUND_GENERAL_CAGE_OPEN)
		if press_ticks > 3 and open_ticks < 64:
			open_ticks += 1
			panels[0].rotation.y = PI + open_ticks * TAU / 256.0
			panels[1].rotation.y = -open_ticks * TAU / 256.0
			for collider in collisions:
				if is_instance_valid(handler):
					handler.move_surface_object_now(collider)
func activate() -> void:
	if pressed:
		return
	pressed = true
