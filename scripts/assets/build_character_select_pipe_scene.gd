extends SceneTree
## Regenerate res://assets/character_select_pipe.tscn from the decomp pipe data.
## Run with: godot --headless --path . --script res://scripts/assets/build_character_select_pipe_scene.gd

const OUTPUT_PATH := "res://assets/character_select_pipe.tscn"


func _initialize() -> void:
	var pipe_script := load("res://assets/character_select_pipe.gd")
	var actor_script := load("res://assets/new_game_intro/native_actor.gd")
	var pipe: Variant = pipe_script.new()
	pipe.name = "CharacterSelectPipe"
	root.add_child(pipe)
	var actor := Node3D.new()
	actor.name = "PipeMesh"
	actor.set_script(actor_script)
	pipe.add_child(actor)
	pipe._actor = actor
	actor.call("load_actor", "warp_pipe")
	pipe._create_collision_wall()
	pipe._collision_wall.remove_from_group(&"libsm64_surface_objects")
	actor.set_script(null)
	actor.get_child(0).name = "Geometry"
	actor.get_child(0).get_child(0).name = "PipeSides"
	actor.get_child(0).get_child(1).name = "PipeTop"
	_set_owner_recursive(pipe, pipe)
	var packed := PackedScene.new()
	if packed.pack(pipe) != OK:
		push_error("Could not pack the character select pipe scene")
		quit(1)
		return
	var result := ResourceSaver.save(packed, OUTPUT_PATH)
	if result != OK:
		push_error("Could not save the character select pipe scene: %d" % result)
	quit(0 if result == OK else 1)


func _set_owner_recursive(node: Node, owner: Node) -> void:
	for child in node.get_children():
		child.owner = owner
		_set_owner_recursive(child, owner)
