# Android presence through Kizzey

## Current status

SG64's sender and member-list cycling code are implemented. The current upstream
Kizzey automation endpoint accepts text but cannot accept a game's application,
images, and `status_display_type`. Android publishing therefore requires the
**proposed Kizzey game bridge**, which awaits the founder's approval.

`~/Kizzey` has not been modified. The proposal is `kizzey-bridge.patch` in this
folder. It adds one isolated foreground service and two authenticated automation
actions, plus notification strings and direct dependencies. It does not change
Kizzey's existing cycling timers, Custom/Experimental/Media/Apps services, or
Gateway implementation.

The patch applies to the inspected checkout (`git apply --check` passed). The
payload model was compiled against that checkout's real Gateway models. The
full companion app/service has **not** been built or watched on a phone; it is a
review proposal, not a claim of a tested Android release.

## Setup after approval and a Kizzey bridge build

1. The founder reviews `kizzey-bridge.patch`, builds Kizzey and installs the APK.
2. Sign in inside Kizzey and enable **Allow other apps to control Kizzey** under
   Automation. Copy its automation key.
3. In SG64 on Android, open Pause → R: Controls → **KIZZEY SETUP** and paste the key.
   This is the automation key, not a Discord token. Leave it blank to disconnect.
4. Choose **RPC LINE CYCLING**, **RPC TITLE / STATUS / DETAILS**, and **RPC INTERVAL**.
   The game owns this timer, with the existing 3–240 second range and step sizes.

The key is stored only in SG64's `user://discord_presence.cfg`. Discord sign-in
and credentials remain inside Kizzey. Desktop presence still uses the native IPC
transport. Other Kizzey RPC modes should be stopped while testing the isolated
game bridge, so another activity publisher does not overwrite the game.

## Contract for founder review

Explicit receiver: `xyz.Kizzey/com.my.kizzy.feature_rpc_base.services.RoutineReceiver`.
Both actions pass through the existing `RoutineGate` key/opt-in check.

- `com.my.kizzy.intent.action.SET_GAME_PRESENCE`
- `com.my.kizzy.intent.action.STOP_GAME_PRESENCE`
- String extras: `key` and `game_presence` (JSON). Keys are never logged.

Updates carry version 1, a random 32-hex game session, increasing sequence,
application ID as a string, activity name, fixed details/state, image keys and
hover text, Unix-second timestamps, and integer `status_display_type` (0 title,
1 state, 2 details). Only the last field changes when cycling. The bridge resolves
uploaded application image keys to Gateway asset IDs and converts timestamps to
milliseconds. Empty details/state are omitted.

SG64 renews a lease every 15 seconds using the same update; identical renewals
send no Discord update. The service ends after 45 seconds without a renewal,
a matching-session stop, or a Kizzey account change. Older sequence updates and
retired sessions cannot replace a newer one. A 5-per-20-second send budget
coalesces to the latest state; Discord pacing can delay a requested 3-second
rotation. This does not increase SG64's minimum interval.

Regenerate/check the proposal without modifying Kizzey:

```sh
python3 addons/discord-rpc-gd/android/kizzey-bridge/prepare_patch.py \
  ~/Kizzey addons/discord-rpc-gd/android/kizzey-bridge.patch
git -C ~/Kizzey apply --check \
  /path/to/SuperGodot64/addons/discord-rpc-gd/android/kizzey-bridge.patch
```

Checks:

```sh
godot --headless --path . --script res://tests/discord_android_regression.gd
python3 tests/kizzey_payload_regression.py
```

The second check uses the local Android Studio Kotlin compiler and serialization
runtime to decode a real SG64-generated payload into the proposed Kotlin model.
It verifies field types, the exact application ID, text preservation, timestamps,
image IDs, selector values and malformed-input rejection. It never logs in or
publishes presence. Android Intent delivery, foreground-service lifecycle and live
Discord appearance/clearing still require a real phone and an approved build.
