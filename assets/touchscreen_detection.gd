extends RefCounted
## Hardware detection, independent of OS marketing categories and mouse emulation.
## Godot's Windows/X11 display servers can report false until actual touch input.

static func windows_digitizer_has_touch(flags: int) -> bool:
	# https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getsystemmetrics
	# SM_DIGITIZER: NID_READY plus integrated or external touch (not a pen alone).
	return (flags & 0x80) != 0 and (flags & 0x03) != 0

static func is_available() -> bool:
	if OS.has_feature("android") or OS.has_feature("ios"):
		return true
	if DisplayServer.get_name() == "headless":
		return false
	# Emulated mouse clicks must not classify a desktop as a touchscreen device.
	var emulating := Input.is_emulating_touch_from_mouse()
	if emulating:
		Input.set_emulate_touch_from_mouse(false)
	var available := DisplayServer.is_touchscreen_available()
	if emulating:
		Input.set_emulate_touch_from_mouse(true)
	if available:
		return true
	if OS.get_name() == "Windows":
		return _windows_touchscreen()
	if OS.get_name() == "Linux":
		return _linux_touchscreen()
	return false

static func _windows_touchscreen() -> bool:
	# Query the real Windows digitizer API once, including Surface/convertible PCs.
	# PowerShell is built into Windows; no .NET-enabled Godot or extra DLL needed.
	var source := 'using System.Runtime.InteropServices; public static class TouchHardware { [DllImport("user32.dll")] public static extern int GetSystemMetrics(int index); }'
	var command := "Add-Type -TypeDefinition '%s'; [TouchHardware]::GetSystemMetrics(94)" % source
	var output: Array = []
	var code := OS.execute("powershell.exe", ["-NoLogo", "-NoProfile", "-NonInteractive", "-Command", command], output, false, false)
	if code != 0 or output.is_empty():
		return false # Genuine touch events are the fallback if PowerShell is unavailable.
	var value := String(output[0]).strip_edges()
	return value.is_valid_int() and windows_digitizer_has_touch(value.to_int())

static func _linux_touchscreen() -> bool:
	# udev distinguishes a touchscreen from a laptop touchpad or drawing tablet.
	const DEVICES := "/run/udev/data"
	if not DirAccess.dir_exists_absolute(DEVICES):
		return false
	for entry in DirAccess.get_files_at(DEVICES):
		if not entry.begins_with("c13:"):
			continue
		var device := FileAccess.open(DEVICES.path_join(entry), FileAccess.READ)
		if device != null and ("\n" + device.get_as_text() + "\n").contains("\nE:ID_INPUT_TOUCHSCREEN=1\n"):
			return true
	return false
