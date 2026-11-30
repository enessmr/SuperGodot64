#!/usr/bin/env python3
"""Build Petari Purple Coin flight and rendered palm positions (Linux/Android)."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys

from build_libsm64_petari_spin import install_sources

SCRIPTS = Path(__file__).resolve().parent
PROJECT = SCRIPTS.parents[1]


def install_patch(directory, name):
    patch = SCRIPTS / name
    if subprocess.run(['git', 'apply', '--reverse', '--check', str(patch)], cwd=directory, capture_output=True).returncode:
        subprocess.run(['git', 'apply', '--check', str(patch)], cwd=directory, check=True)
        subprocess.run(['git', 'apply', str(patch)], cwd=directory, check=True)


def stage(source, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    temporary = destination.with_name(destination.name + '.flight-new')
    shutil.copy2(source, temporary)
    os.replace(temporary, destination)
    print('Installed', destination, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('binding_source', type=Path)
    args = parser.parse_args()
    source = args.binding_source.resolve()
    extension = source / 'extension'
    native = extension / 'libsm64'
    install_sources(native)
    install_patch(native, 'libsm64-palm-positions.patch')
    install_patch(source, 'libsm64-godot-palm-positions.patch')
    sconstruct = extension / 'SConstruct'
    content = sconstruct.read_text()
    content = content.replace('env.Append(LIBPATH=["libsm64/dist/"])',
        'env.Append(LIBPATH=["libsm64/dist-petari-android/" if env["platform"] == "android" else "libsm64/dist/"])')
    sconstruct.write_text(content)
    destination = PROJECT / 'addons/libsm64_godot/extension/bin'
    ndk_path = os.environ.get('ANDROID_NDK_HOME') or os.environ.get('ANDROID_NDK_ROOT')
    ndk = Path(ndk_path) if ndk_path else None
    platforms = [('linux', 'gcc', 'build', 'dist', 'x86_64', [])]
    cc = ndk / 'toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang' if ndk else None
    if cc and cc.exists():
        platforms.append(('android', str(cc), 'build-petari-android', 'dist-petari-android', 'arm64', ['android_api_level=24', f'ANDROID_HOME={ndk.parents[1]}', f'ndk_version={ndk.name}']))
    environment = os.environ.copy()
    environment['PYTHONPATH'] = str(PROJECT / '.godot/native_build/python') + os.pathsep + environment.get('PYTHONPATH', '')
    if ndk:
        environment['ANDROID_NDK_ROOT'] = str(ndk)
    shutil.copy2(SCRIPTS / 'hand-build-profile.json', extension / 'hand-build-profile.json')
    for platform, compiler, build, dist, arch, options in platforms:
        subprocess.run(['make', '-j4', f'CC={compiler}', f'BUILD_DIR={build}', f'DIST_DIR={dist}', 'lib'], cwd=native, check=True)
        library = destination / ('android/arm64/libsm64.so' if platform == 'android' else 'libsm64.so')
        stage(native / dist / 'libsm64.so', library)
        for target in ('template_debug', 'template_release'):
            subprocess.run([sys.executable, '-m', 'SCons', '-j4', f'platform={platform}', f'target={target}',
                f'arch={arch}', 'use_llvm=yes', 'build_profile=hand-build-profile.json', *options], cwd=extension, env=environment, check=True)
            name = f'libsm64gd.{platform}.{target}.{arch}.so'
            stage(source / 'addons/libsm64_godot/extension/bin' / name, destination / name)


if __name__ == '__main__':
    main()
