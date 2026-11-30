extends Node
const LOADER = preload("res://assets/scene_loader.gd")
var failures := 0
var checks := 0
var frames := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _process(_delta: float) -> void: frames += 1
func _ready() -> void: _run.call_deferred()
func _run() -> void:
	var loader = CustomGlobals.scene_loader
	var interior := "res://assets/castle_interior.tscn"
	var start := Time.get_ticks_usec()
	check(CustomGlobals.prepare_scene(interior) == OK, "interior request starts")
	var request_ms := (Time.get_ticks_usec() - start) / 1000.0
	check(request_ms < 100, "request returns without a synchronous scene load")
	var before := frames
	var packed: PackedScene = await loader.fetch(interior)
	var first_ms := (Time.get_ticks_usec() - start) / 1000.0
	check(packed != null, "background scene load completes")
	check(frames > before, "main thread renders/processes while resource loads")
	start = Time.get_ticks_usec()
	var cached: PackedScene = await loader.fetch(interior)
	var cached_ms := (Time.get_ticks_usec() - start) / 1000.0
	check(cached == packed and cached_ms < 5, "repeat scene request reuses retained PackedScene")
	var uid := ResourceLoader.get_resource_uid(interior)
	check(LOADER.canonical_path(ResourceUID.id_to_text(uid)) == interior, "UID resolves to scene path without loading it")
	check(await loader.fetch("res://tests/does-not-exist.tscn") == null, "invalid scene fails without a stuck request")
	var instance := packed.instantiate()
	var lookup = instance.find_child("WingCapLookUpWarp", true, false)
	check(lookup != null and lookup.destination_scene == null and lookup.destination_path == "res://assets/wing_cap_course.tscn", "castle warp stores Wing Cap destination lazily")
	instance.free()
	# A separate tiny loader proves the resource-retention limit without altering gameplay cache.
	var small = LOADER.new()
	add_child(small)
	for i in 5:
		var root := Node.new()
		root.name = "Cached%d" % i
		var fixture := PackedScene.new()
		fixture.pack(root)
		var path := "user://loading_fixture_%d.tscn" % i
		ResourceSaver.save(fixture, path)
		root.free()
		check(await small.fetch(path) != null, "fixture %d loads" % i)
	check(small._cache.size() == LOADER.CACHE_LIMIT, "scene cache remains bounded")
	check(not small._cache.has("user://loading_fixture_0.tscn"), "oldest scene is evicted")
	small.queue_free()
	print("SCENE_LOADING request_ms=%.3f first_ms=%.3f cached_ms=%.3f processing_frames=%d" % [request_ms, first_ms, cached_ms, frames-before])
	print("Scene loading: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
