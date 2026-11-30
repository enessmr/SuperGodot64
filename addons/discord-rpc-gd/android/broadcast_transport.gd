extends RefCounted
## Android APIs accessed through Godot's built-in Java bridge; no shell commands.
func available() -> bool:
	return OS.get_name() == "Android" and Engine.has_singleton("AndroidRuntime") and Engine.has_singleton("JavaClassWrapper")

func send(action: String, key: String, json: String) -> bool:
	if not available() or key.is_empty(): return false
	var wrapper = Engine.get_singleton("JavaClassWrapper")
	var runtime = Engine.get_singleton("AndroidRuntime")
	var intent_class = wrapper.wrap("android.content.Intent")
	var intent = intent_class.Intent(action)
	intent.setClassName("xyz.Kizzey", "com.my.kizzy.feature_rpc_base.services.RoutineReceiver")
	intent.putExtra("key", key)
	intent.putExtra("game_presence", json)
	runtime.getActivity().sendBroadcast(intent)
	return true
