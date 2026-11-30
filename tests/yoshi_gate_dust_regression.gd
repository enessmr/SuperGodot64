extends Node3D

func _ready() -> void:
	var dust := SM64ParticleSystem.ensure_for_node(self)
	var gate := preload("res://assets/Chain_Chomp_Gate.tscn").instantiate() as ChainChompGate3D
	add_child(gate)
	var children_before := get_child_count()
	gate.break_gate()
	assert(gate.broken and not gate.visible)
	assert(get_child_count() == children_before)
	assert(dust.particles.size() == 32)
	for particle in dust.particles:
		assert(particle.behavior == "dust" or particle.behavior == "animation")
	print("YOSHI_GATE_DUST_REGRESSION_PASS")
	get_tree().quit()
