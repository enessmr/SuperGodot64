# LibSM64 extension hot reload

Open this project in the Godot editor, then run from the project root:

```bash
python scripts/native/watch_libsm64_extension.py
```

The watcher rebuilds the Linux native library and GDExtension when files in
the native checkout's `extension/src` or `extension/libsm64/src` change, or when
the native build scripts, patches, or embedded `.m64` sequences change. Completed libraries
are copied into `addons/libsm64_godot/extension/bin` atomically. The extension's
`reloadable = true` setting makes the **editor** reload a new debug build.
The fallback C++ build enables `HOT_RELOAD_ENABLED` for the debug library so
existing extension objects can be recreated during that reload.

If the editor already loaded a debug library built without that flag, restart
the editor once after rebuilding. Later source edits can reload normally.

Godot reloads extensions in the editor; a separately running game process keeps
its loaded native code until it is restarted. Stop a playtest before rebuilding
if you need to test a native change immediately.
