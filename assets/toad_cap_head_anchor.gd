@tool
extends Node3D

## Follows Toad's head bone while matching the imported skinned mesh scale.
@export var bone_index := 11

func _ready() -> void:
	_update_from_bone()

func _process(_delta: float) -> void:
	_update_from_bone()

func _update_from_bone() -> void:
	var skeleton := get_parent() as Skeleton3D
	if skeleton == null or bone_index < 0 or bone_index >= skeleton.get_bone_count():
		return
	var skinned := skeleton.get_node_or_null("skinned") as MeshInstance3D
	var mesh_scale := skinned.scale if skinned else Vector3.ONE
	var pose := skeleton.get_bone_global_pose(bone_index)
	var inherited_scale := skeleton.global_basis.get_scale()
	var inverse_scale := Vector3(1.0 / inherited_scale.x, 1.0 / inherited_scale.y, 1.0 / inherited_scale.z)
	transform = Transform3D(pose.basis.scaled(inverse_scale), pose.origin * mesh_scale)
