extends Node
## Load resources off the main thread; instantiate gameplay only through SceneTree.
## Three recent PackedScenes retain shared assets for door/course return trips.
const CACHE_LIMIT := 3
const LOAD_TIMEOUT_MSEC := 15000
var _cache: Dictionary = {}
var _recent: Array[String] = []
var _requests: Dictionary = {}
var _failures: Dictionary = {}
var _pins: Dictionary = {}

static func canonical_path(path: String) -> String:
	if path.begins_with("uid://"):
		var id := ResourceUID.text_to_id(path)
		return ResourceUID.get_id_path(id) if ResourceUID.has_id(id) else path
	return path.simplify_path()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func request(path: String) -> Error:
	path = canonical_path(path)
	if _cache.has(path):
		_touch(path)
		return OK
	if _requests.has(path): return OK
	if not ResourceLoader.exists(path, "PackedScene"): return ERR_FILE_NOT_FOUND
	_failures.erase(path)
	var result := ResourceLoader.load_threaded_request(path, "PackedScene", false)
	if result == OK: _requests[path] = true
	else: _failures[path] = result
	return result

func _process(_delta: float) -> void:
	for path in _requests.keys(): _collect(path)

func _collect(path: String) -> void:
	if not _requests.has(path): return
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return
	_requests.erase(path)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		# get() never waits here: status has already reported completion.
		var packed := ResourceLoader.load_threaded_get(path) as PackedScene
		if packed != null:
			remember(packed)
			return
	_failures[path] = ERR_CANT_OPEN

func remember(packed: PackedScene) -> void:
	var path := canonical_path(packed.resource_path)
	if path.is_empty(): return
	_cache[path] = packed
	_touch(path)
	_trim()

func _touch(path: String) -> void:
	_recent.erase(path)
	_recent.append(path)

func _trim() -> void:
	for path in _recent.duplicate():
		if _cache.size() <= CACHE_LIMIT: return
		if int(_pins.get(path, 0)) > 0: continue
		_cache.erase(path)
		_recent.erase(path)

func loaded(path: String) -> PackedScene:
	path = canonical_path(path)
	_collect(path)
	if _cache.has(path):
		_touch(path)
		return _cache[path]
	return null

func failed(path: String) -> bool:
	return _failures.has(canonical_path(path))

func fetch(path: String) -> PackedScene:
	path = canonical_path(path)
	_pins[path] = int(_pins.get(path, 0)) + 1
	var result: PackedScene
	if request(path) == OK:
		var deadline := Time.get_ticks_msec() + LOAD_TIMEOUT_MSEC
		while _requests.has(path):
			_collect(path)
			if _requests.has(path): await get_tree().process_frame
			if Time.get_ticks_msec() >= deadline:
				break
		result = loaded(path)
	_pins[path] -= 1
	if _pins[path] == 0: _pins.erase(path)
	_trim()
	return result
