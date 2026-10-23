class_name PhysicsQueryProbe3D
extends Node3D

## Test-only adapter that performs direct-space queries in a real physics callback.
signal query_completed

enum QueryKind { NONE, RAY, SHAPE }

var _pending_kind: int = QueryKind.NONE
var _ray_parameters: PhysicsRayQueryParameters3D
var _shape_parameters: PhysicsShapeQueryParameters3D
var _shape_max_results: int = 32
var _ray_result: Dictionary = {}
var _shape_result: Array[Dictionary] = []
var last_query_ran_in_physics_frame: bool = false
var last_query_had_valid_space: bool = false

func intersect_ray(query: PhysicsRayQueryParameters3D) -> Dictionary:
	assert(_pending_kind == QueryKind.NONE, "Only one physics probe query may be pending")
	_ray_parameters = query
	_pending_kind = QueryKind.RAY
	await query_completed
	return _ray_result

func intersect_shape(query: PhysicsShapeQueryParameters3D, max_results: int = 32) -> Array[Dictionary]:
	assert(_pending_kind == QueryKind.NONE, "Only one physics probe query may be pending")
	_shape_parameters = query
	_shape_max_results = max_results
	_pending_kind = QueryKind.SHAPE
	await query_completed
	return _shape_result

func _physics_process(_delta: float) -> void:
	if _pending_kind == QueryKind.NONE:
		return
	last_query_ran_in_physics_frame = Engine.is_in_physics_frame()
	var physics_space: PhysicsDirectSpaceState3D = PhysicsSpaceQuery3D.state_for(self)
	last_query_had_valid_space = physics_space != null
	match _pending_kind:
		QueryKind.RAY:
			_ray_result = PhysicsSpaceQuery3D.intersect_ray(self, _ray_parameters)
		QueryKind.SHAPE:
			_shape_result = PhysicsSpaceQuery3D.intersect_shape(self, _shape_parameters, _shape_max_results)
	_pending_kind = QueryKind.NONE
	query_completed.emit()
