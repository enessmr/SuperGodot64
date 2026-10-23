@tool
extends EditorScenePostImport

func _post_import(scene: Node) -> Object:
	preload("res://assets/cap_logo_material.gd").apply_to(scene)
	return scene
