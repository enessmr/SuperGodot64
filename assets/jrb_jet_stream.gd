extends "res://assets/sm64_object.gd"

var _bubbles: GPUParticles3D

func _ready() -> void:
	super._ready()
	_bubbles = GPUParticles3D.new()
	_bubbles.name = "RisingBubbles"
	_bubbles.amount = 60
	_bubbles.lifetime = 2.4
	_bubbles.emitting = true
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 1.5
	process.direction = Vector3.UP
	process.initial_velocity_min = 2.0
	process.initial_velocity_max = 3.5
	process.gravity = Vector3.ZERO
	_bubbles.process_material = process
	var mesh := SphereMesh.new()
	mesh.radius = 0.055
	mesh.height = 0.11
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.75, 0.94, 1.0, 0.55)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.0
	mesh.material = material
	_bubbles.draw_pass_1 = mesh
	add_child(_bubbles)

func _tick() -> void:
	var offset := mario_position() - global_position
	if Vector2(offset.x, offset.z).length() > 2.8 or offset.y < -1.0 or offset.y > 13.0:
		return
	# The stream provides lift even without a metal cap.
	mario.velocity.y = maxf(mario.velocity.y, 6.0)
