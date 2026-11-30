extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		push_error("Run with isolated XDG_DATA_HOME under /tmp.")
		quit(1)
		return
	var globals: Node = root.get_node("CustomGlobals")
	var source := Node3D.new()
	source.name = "Source"
	root.add_child(source)
	current_scene = source
	var destination := Node3D.new()
	destination.name = "DestinationWithoutMario"
	var packed := PackedScene.new()
	packed.pack(destination)
	destination.free()
	var path := "user://scene_transition_reveal_regression.tscn"
	ResourceSaver.save(packed, path)
	globals.pending_reveal = {"shape": "color", "ticks": 16, "color": Color.WHITE}
	globals.change_scene_async(path)
	var outcome: Array = await globals.scene_swap_completed
	var valid: bool = outcome[1] == OK and current_scene != null \
		and current_scene.name == "DestinationWithoutMario" \
		and globals.pending_reveal.is_empty() \
		and globals.transition.active and globals.transition.opening
	if not valid:
		push_error("Scene swap must uncover a destination even without a Mario entry callback")
	print("Scene transition reveal regression: ", "PASS" if valid else "FAIL")
	quit(0 if valid else 1)
