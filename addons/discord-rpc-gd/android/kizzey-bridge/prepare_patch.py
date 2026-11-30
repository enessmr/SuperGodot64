"""Create a founder-review patch without changing the Kizzey checkout."""
import argparse, difflib
from pathlib import Path
parser = argparse.ArgumentParser()
parser.add_argument('checkout', type=Path)
parser.add_argument('output', type=Path)
args = parser.parse_args()
HERE = Path(__file__).resolve().parent
changes = {}
controller = 'feature_rpc_base/src/main/java/com/my/kizzy/feature_rpc_base/services/RoutineController.kt'
text = (args.checkout/controller).read_text()
needle = '            ACTION_START_APP_DETECTION -> startAppDetectionRpc(context)'
assert needle in text
changes[controller] = text.replace(needle, '''            GamePresenceService.UPDATE -> GamePresenceService.deliver(context, intent)
            GamePresenceService.STOP -> GamePresenceService.stop(context, intent)
''' + needle, 1)
manifest = 'app/src/main/AndroidManifest.xml'
text = (args.checkout/manifest).read_text()
needle = '                <action android:name="com.my.kizzy.intent.action.SET_PRESENCE" />'
assert needle in text
text = text.replace(needle, needle + '''
                <action android:name="com.my.kizzy.intent.action.SET_GAME_PRESENCE" />
                <action android:name="com.my.kizzy.intent.action.STOP_GAME_PRESENCE" />''', 1)
text = text.replace('    </application>', '''        <service
            android:name=".feature_rpc_base.services.GamePresenceService"
            android:exported="false"
            android:foregroundServiceType="mediaPlayback" />
    </application>''', 1)
changes[manifest] = text
changes['feature_rpc_base/src/main/java/com/my/kizzy/feature_rpc_base/services/GamePresenceService.kt'] = (HERE/'services/GamePresenceService.kt').read_text()
changes['common/resources/src/main/res/values/game_presence.xml'] = (HERE/'game_presence_strings.xml').read_text()
build = 'feature_rpc_base/build.gradle.kts'
text = (args.checkout/build).read_text()
needle = 'dependencies {'
assert needle in text
changes[build] = text.replace(needle, needle + "\n    implementation(projects.gateway)\n    implementation(libs.bundles.network.ktor)", 1)
patch = []
for path, new in changes.items():
    exists = (args.checkout/path).is_file()
    old = (args.checkout/path).read_text() if exists else ''
    patch.append(f'diff --git a/{path} b/{path}\n')
    if not exists: patch.append('new file mode 100644\n')
    for line in difflib.unified_diff(old.splitlines(True), new.splitlines(True),
            fromfile='a/'+path if exists else '/dev/null', tofile='b/'+path):
        if not line.endswith('\n'):
            patch.extend([line + '\n', '\\ No newline at end of file\n'])
        else:
            patch.append(line)
args.output.write_text(''.join(patch))
print(f'Prepared {len(changes)}-file patch: {args.output}')
