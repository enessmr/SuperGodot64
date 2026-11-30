#!/usr/bin/env python3
"""Install/rebuild the normal-gravity Petari spin actions in the local libsm64."""
import argparse
from pathlib import Path
import os
import shutil
import subprocess

SCRIPTS = Path(__file__).resolve().parent

def install_sources(native):
    game = native / 'src/decomp/game'
    for name in ('mario_petari_spin.c', 'mario_petari_spin.h'):
        target = game / name
        source = (SCRIPTS / 'petari_spin' / name).read_text()
        if not target.exists() or target.read_text() != source:
            target.write_text(source)
    edits = {
        'mario_actions_airborne.c': ('        case ACT_TWIRLING:',
            '        case ACT_PETARI_SPIN_AIR: cancel = act_petari_spin_air(m); break;\n'),
        'mario_actions_moving.c': ('        case ACT_WALKING:',
            '        case ACT_PETARI_SPIN_GROUND: cancel = act_petari_spin_ground(m); break;\n'),
    }
    for name, (needle, insertion) in edits.items():
        target = game / name
        content = target.read_text()
        if '#include "mario_petari_spin.h"' not in content:
            content = '#include "mario_petari_spin.h"\n' + content
        if insertion.strip() not in content:
            # Restrict insertion to the executor switch, not helper switches.
            executor = content.index('s32 mario_execute_')
            at = content.index(needle, executor)
            content = content[:at] + insertion + content[at:]
        if target.read_text() != content:
            target.write_text(content)
    target = game / 'mario_actions_airborne.c'
    content = target.read_text()
    if 'case ACT_PETARI_FLY:' not in content:
        content = content.replace('        case ACT_PETARI_SPIN_AIR:',
            '        case ACT_PETARI_FLY: cancel = act_petari_fly(m); break;\n        case ACT_PETARI_SPIN_AIR:')
        target.write_text(content)
    target = game / 'mario_step.c'
    content = target.read_text()
    if '#include "mario_petari_spin.h"' not in content:
        content = '#include "mario_petari_spin.h"\n' + content
    content = content.replace('if (m->action != ACT_FLYING) {',
        'if (m->action != ACT_FLYING && m->action != ACT_PETARI_SPIN_AIR) {')
    # Vertical wind is a separate SM64 environmental force, not SMG gravity.
    content = content.replace('    apply_vertical_wind(m);',
        '    if (m->action != ACT_PETARI_SPIN_AIR) apply_vertical_wind(m);')
    content = content.replace('m->action != ACT_FLYING && m->action != ACT_PETARI_SPIN_AIR)',
        'm->action != ACT_FLYING && m->action != ACT_PETARI_SPIN_AIR && m->action != ACT_PETARI_FLY)')
    content = content.replace('if (m->action != ACT_PETARI_SPIN_AIR) apply_vertical_wind(m);',
        'if (m->action != ACT_PETARI_SPIN_AIR && m->action != ACT_PETARI_FLY) apply_vertical_wind(m);')
    if target.read_text() != content:
        target.write_text(content)

    api = native / 'src/libsm64.c'
    content = api.read_text()
    if '#include "decomp/game/mario_petari_spin.h"' not in content:
        content = content.replace('#include "decomp/game/mario.h"',
            '#include "decomp/game/mario.h"\n#include "decomp/game/mario_petari_spin.h"')
    call = '    set_mario_action(gMarioState, action, actionArg);'
    replacement = '''    if (action == ACT_TWIRLING && actionArg == PETARI_SPIN_GROUND_ARG) {
        action = ACT_PETARI_SPIN_GROUND;
        actionArg = 0;
    } else if (action == ACT_TWIRLING && actionArg == PETARI_SPIN_AIR_ARG) {
        action = ACT_PETARI_SPIN_AIR;
        actionArg = 0;
    }
    set_mario_action(gMarioState, action, actionArg);'''
    if 'actionArg == PETARI_SPIN_GROUND_ARG' not in content:
        content = content.replace(call, replacement)
    if 'actionArg == PETARI_FLY_ARG' not in content:
        content = content.replace(call, '''    if (action == ACT_TWIRLING && actionArg == PETARI_FLY_ARG) {
        if (gMarioState->action == ACT_PETARI_FLY) {
            gMarioState->actionArg = (gMarioState->actionArg & 0xFF) | (24 << 8);
            return;
        }
        action = ACT_PETARI_FLY;
        actionArg = 0;
    }
''' + call)
    content = content.replace('''    if (action == ACT_TWIRLING && actionArg == PETARI_FLY_ARG) {
        action = ACT_PETARI_FLY;''', '''    if (action == ACT_TWIRLING && actionArg == PETARI_FLY_ARG) {
        if (gMarioState->action == ACT_PETARI_FLY) {
            gMarioState->actionArg = (gMarioState->actionArg & 0xFF) | (24 << 8);
            return;
        }
        action = ACT_PETARI_FLY;''')
    if api.read_text() != content:
        api.write_text(content)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('native', type=Path)
    args = parser.parse_args()
    native = args.native.resolve()
    install_sources(native)
    subprocess.run(['make', '-j4', 'CC=gcc', 'lib'], cwd=native, check=True)
    target = SCRIPTS.parents[1] / 'addons/libsm64_godot/extension/bin/libsm64.so'
    staged = target.with_suffix('.so.spin-new')
    shutil.copy2(native / 'dist/libsm64.so', staged)
    os.replace(staged, target)
    print('Installed', target)
    ndk_path = os.environ.get('ANDROID_NDK_HOME') or os.environ.get('ANDROID_NDK_ROOT')
    toolchain = Path(ndk_path) / 'toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang' if ndk_path else None
    if toolchain and toolchain.exists():
        subprocess.run(['make', '-j4', f'CC={toolchain}',
            'BUILD_DIR=build-petari-android', 'DIST_DIR=dist-petari-android', 'lib'],
            cwd=native, check=True)
        android_target = SCRIPTS.parents[1] / 'addons/libsm64_godot/extension/bin/android/arm64/libsm64.so'
        android_staged = android_target.with_suffix('.so.spin-new')
        shutil.copy2(native / 'dist-petari-android/libsm64.so', android_staged)
        os.replace(android_staged, android_target)
        print('Installed', android_target)

if __name__ == '__main__':
    main()
