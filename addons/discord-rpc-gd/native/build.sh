#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
godot_cpp="${GODOT_CPP_PATH:-.godot/native_build/libsm64-godot/extension/godot-cpp}"
platform="${TARGET_PLATFORM:-linux}"
compiler=g++
output=libsg64_discord_ipc.so
flags=(-fPIC -pthread -ldl)
if [[ "$platform" == windows ]]; then
    compiler=x86_64-w64-mingw32-g++
    output=sg64_discord_ipc.dll
    flags=(-include addons/discord-rpc-gd/native/mingw_compat.hpp -static)
fi
"$compiler" -std=c++17 -shared -O2 ${CXXFLAGS:-} -I"$godot_cpp/include" -I"$godot_cpp/gen/include" -I"$godot_cpp/gdextension" addons/discord-rpc-gd/native/discord_ipc.cpp "$godot_cpp/bin/libgodot-cpp.$platform.template_release.x86_64.a" "${flags[@]}" -o "addons/discord-rpc-gd/native/$output"
