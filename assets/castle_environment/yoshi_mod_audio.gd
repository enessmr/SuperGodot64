class_name YoshiModAudio
extends RefCounted
## One-shot, world-positioned samples from the Rideable Yoshi mod.

static func play_at(source: Node3D, stream: AudioStream, volume_db := 0.0) -> AudioStreamPlayer3D:
	var parent := source.get_tree().current_scene as Node3D
	if parent == null:
		parent = source.get_parent() as Node3D
	if parent == null:
		return null
	var player := AudioStreamPlayer3D.new()
	player.name = "YoshiModSfx"
	player.stream = stream
	player.volume_db = volume_db
	player.max_distance = 60.0
	parent.add_child(player)
	player.global_position = source.global_position + Vector3.UP * 0.8
	player.finished.connect(player.queue_free)
	player.play()
	return player
