"""Compile the proposed payload model against Kizzey's real Gateway model.
No Kizzey edits, Discord login, network calls or Android account are used.
"""
import os, pathlib, subprocess, tempfile
ROOT = pathlib.Path(__file__).resolve().parents[1]
KIZZEY = pathlib.Path.home()/'Kizzey'
KOTLIN = pathlib.Path('/opt/android-studio/plugins/Kotlin/kotlinc/lib')
SERIAL = pathlib.Path('/opt/android-studio/plugins/gemini/lib')
GODOT = os.environ.get('GODOT', 'godot')
MODEL = ROOT/'addons/discord-rpc-gd/android/kizzey-bridge/services/GamePresenceService.kt'
with tempfile.TemporaryDirectory(prefix='sg64-kizzey-payload-') as temp:
    out = pathlib.Path(temp)
    fixture = out/'payload.json'
    env = os.environ | {'XDG_DATA_HOME': str(out/'data'), 'SG64_TEST_PAYLOAD_PATH': str(fixture)}
    subprocess.run([GODOT,'--headless','--path',str(ROOT),'--script','res://tests/discord_android_regression.gd'],env=env,check=True,timeout=30)
    source = MODEL.read_text()
    # Compile the exact model from the proposal, not a second implementation of it.
    model = out/'GamePresence.kt'
    model.write_text('''package com.my.kizzy.feature_rpc_base.services
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerialName
import kizzy.gateway.entities.presence.*
''' + source[source.index('@Serializable\ninternal data class GameAsset'):])
    test = out/'Main.kt'
    test.write_text('''package com.my.kizzy.feature_rpc_base.services
import kotlinx.serialization.json.Json
fun main(args: Array<String>) {
    val p = Json.decodeFromString<GamePresence>(java.io.File(args[0]).readText())
    check(p.valid())
    check(p.applicationId == "1544689931560026183")
    val presence = p.toPresence(mapOf("peach_interior_1f_dc" to "123456789012345678"))
    val activity = presence.activities!!.single()!!
    check(activity.statusDisplayType == 2)
    check(activity.details == "Riding Yoshi" && activity.state == "Castle Interior")
    check(activity.assets!!.largeImage == "123456789012345678")
    check(activity.timestamps!!.start == p.start * 1000)
    check(!p.copy(version = 2).valid())
    check(!p.copy(session = "x").valid())
    check(!p.copy(sequence = -1).valid())
    check(!p.copy(applicationId = "not-an-id").valid())
    check(!p.copy(display = 3).valid())
    check(!p.copy(name = " ").valid())
    check(!p.copy(details = "界".repeat(43)).valid())
    check(!p.copy(start = Long.MAX_VALUE).valid())
    for (field in 0..2) {
        val a = p.copy(display = field).toPresence(emptyMap()).activities!!.single()!!
        check(a.statusDisplayType == field && a.details == activity.details && a.state == activity.state)
    }
    println("Kizzey compiled payload: exact app ID, wire decoding, fixed text, images, timestamps, validation and 3 display fields passed")
}
''')
    serial_jars = [SERIAL/'kotlinx-serialization-core-jvm-1.7.3.jar', SERIAL/'kotlinx-serialization-json-jvm-1.7.3.jar']
    classpath = os.pathsep.join(str(p) for p in [KOTLIN/'kotlin-stdlib.jar', *serial_jars])
    sources = list((KIZZEY/'gateway/src/main/java/kizzy/gateway/entities/presence').glob('*.kt'))
    command = ['java','-cp',str(KOTLIN/'*'),'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler',
               '-no-stdlib','-no-reflect','-cp',classpath,
               '-Xplugin='+str(KOTLIN/'kotlinx-serialization-compiler-plugin.jar'),
               '-d',str(out/'proof.jar'),*[str(p) for p in sources],str(model),str(test)]
    subprocess.run(command,check=True,timeout=90)
    subprocess.run(['java','-cp',str(out/'proof.jar')+os.pathsep+classpath,
                    'com.my.kizzy.feature_rpc_base.services.MainKt',str(fixture)],check=True,timeout=30)
