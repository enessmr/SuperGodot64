# Discord presence

Uses this addon's existing DiscordRPC GDExtension binaries. No additional native library is needed.

Open **Project → Tools → Configure Discord Presence** (or select `presence_config.tres` in the FileSystem). Set your Discord application ID, enable editor and/or game activity, edit the text and image keys, and save the resource. ID `0` disables connections. Editor and game can share the same configuration, and each has its own enable checkbox. Scene display publishes only the scene filename, not an absolute path. Image keys must match assets uploaded to your Discord application.

If Discord was closed when connection was attempted, start Discord and toggle the corresponding Enabled checkbox off and back on. Wait at least the configured update interval between toggles. The integration does not repeatedly create SDK connections while Discord is unavailable. Headless runs skip Discord entirely.

Optional gameplay text overrides:

```gdscript
DiscordRPCLoader.set_activity("Riding Yoshi", "Castle Grounds")
DiscordRPCLoader.reset_activity()
```

## Editor crash repair

The supplied 1.3.1 Linux debug binary's `EditorPresence::_process` calls `get_edited_scene_root()` at offset `0x7d89d`, then immediately calls `get_scene_file_path()` on the result at `0x7d8ad`, without a null check. No edited scene (for example, an editor with only resources open or a closing scene) makes that path unsafe. Its GDScript plugin also repeatedly added or freed that native node on unrelated settings changes.

The plugin now uses `presence_session.gd` and the existing `DiscordRPC` singleton. It never instantiates the unsafe native `EditorPresence` class. Scene validity is checked before reading its path. Activity fields are bounded to 127 UTF-8 bytes, callbacks are only run after a successful connection, and shutdown is idempotent. The original native class remains in the vendor binaries; do not instantiate it directly.

Run `godot --headless --path . --script res://tests/discord_presence_regression.gd` for the isolated fake-backend regression checks. They do not publish Discord activity. A live Discord account/application test still requires your application ID.

## Automatic scene presence

During gameplay, scene changes update presence immediately. `Scene Presence` in the configuration Inspector contains editable scene-filename-to-asset and scene-filename-to-title dictionaries. Unmapped scenes use your `Large Image` fallback (`game`) and a readable scene name. Disable `Automatic Scene Images` to use your fixed image everywhere.

The current mappings use the uploaded keys: `bob_omb_battlefield`, `eternal_luigi_place` (courtyard), `file_select_dc`, `peach_castle_dc`, `peach_interior_1f_dc`, `mario_head` (interactive title/head scene), and `title_screen` (intro logo). `game` remains the fallback image.

The editor releases its presence connection while a debug game is running, so editing a different scene cannot overwrite the game activity. Editor presence resumes after the game stops.

`Application ID` is a text field: paste all digits exactly. This avoids the precision loss of the Inspector's numeric widget for Discord's long integer IDs. The native backend still receives a 64-bit integer.

## Member-list status cycling

Pause → R: Controls → **RPC LINE CYCLING** controls the status text shown below
your name in Discord's member list. The expanded Rich Presence card's details
and status stay fixed. Cycling defaults to ON. **RPC TITLE**, **RPC STATUS**, and
**RPC DETAILS** select which fields participate; at least one stays selected.
With cycling OFF the first selected field stays displayed.

**RPC INTERVAL** ranges from **3.00 to 240.00 seconds** (default 15.00):

- Left/Right: decrease/increase by 0.05 seconds.
- Hold L and use either D-pad or joystick: 0.50 seconds.
- Hold L and use D-pad and joystick together in the same direction: 1.00 second.

Preferences are saved in `user://discord_presence.cfg`. Editor presence does not
cycle. Discord's own client rate limits may delay visible changes.

### Native transport

The old Game SDK binary has no `status_display_type` property. The small
`native/discord_ipc.gdextension` adds nonblocking local Discord IPC for Linux and
Windows; `native/ipc_backend.gd` sends the documented activity field directly.
The existing SDK remains a fallback on platforms without the bridge (fixed
member-list title only). No user token or additional account login is needed.
Restart Godot after installing the new extension so its class is registered.
Linux and Windows binaries are included; Windows is cross-compiled and needs a
real Windows/Discord runtime test. Linux wire tests use a temporary fake server
and never publish your presence.

Build Linux with `bash addons/discord-rpc-gd/native/build.sh`. Set
`GODOT_CPP_PATH` to a compatible built godot-cpp tree if using another checkout.
For Windows, build godot-cpp for Windows first (the optional `native/build_profile.json`
keeps it small) and use
`TARGET_PLATFORM=windows GODOT_CPP_PATH=/path/to/godot-cpp bash addons/discord-rpc-gd/native/build.sh`.

Run `python3 tests/discord_ipc_regression.py` for the local handshake, partial
reads, ping/pong, fixed card text, and member-list selector wire checks.

## Android companion (pending founder approval)

Android uses the Kizzey sender in `android/kizzey_backend.gd`. Sign-in stays in
Kizzey; SG64 stores only its automation key. On Android, **KIZZEY SETUP** appears
in the in-game Controls list. The required companion endpoint is prepared as
`android/kizzey-bridge.patch` for the founder to review; the cloned Kizzey project
has not been modified. The stock app cannot publish this game payload yet.
See `android/README.md` for the contract, setup and remaining phone validation.
