extends "res://assets/new_game_intro/native_actor.gd"
## Renders the original JRB N64 display lists exported from the local SM64 source.

func load_jrb_actor(actor: String) -> void:
	asset_folder = "res://assets/jrb_actors/"
	load_actor(actor)

func pose_animation(index: int, frame: float) -> void:
	var animations: Array = data.get("animations", [])
	if animations.is_empty():
		pose(frame)
		return
	var animation: Dictionary = animations[clampi(index, 0, animations.size() - 1)]
	data.values = animation.values
	data.indices = animation.indices
	data.frames = animation.frames
	data.loop = animation.loop
	pose(frame)
