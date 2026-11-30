#!/usr/bin/env python3
"""Adapt Coop Deluxe Luigi's Fast3D geometry to the local libsm64 C macros."""

from pathlib import Path
import re
import sys


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets/characters/coopdx_luigi/fast3d"
CUSTOM_TEXTURES = (
    "l_logo", "l_blend", "l_cap", "hair_sideburn",
    "add_sideburn", "skin_sideburn", "mustache",
)


def prepare(native: Path, mario_source: Path) -> None:
    target = native / "src/decomp/mario"
    # Coop Deluxe uses zero normal components on some color-only vertices.
    # libsm64's vec3f_normalize divides by zero for a zero-length normal,
    # producing NaNs that Godot then warns about for every rendered frame.
    adapter_path = native / "src/gfx_adapter.c"
    adapter = adapter_path.read_text()
    if "safe_normalize_render_normal" not in adapter:
        adapter = adapter.replace(
            '#include "gfx_adapter_commands.h"',
            '#include "gfx_adapter_commands.h"\n#include <math.h>\n\n'
            'static void safe_normalize_render_normal(float *normal) {\n'
            '    float length_squared = normal[0] * normal[0] + normal[1] * normal[1] + normal[2] * normal[2];\n'
            '    if (!isfinite(length_squared) || length_squared <= 1e-12f) {\n'
            '        normal[0] = 0.0f; normal[1] = 1.0f; normal[2] = 0.0f;\n'
            '        return;\n'
            '    }\n'
            '    float inverse_length = 1.0f / sqrtf(length_squared);\n'
            '    normal[0] *= inverse_length; normal[1] *= inverse_length; normal[2] *= inverse_length;\n'
            '}\n',
            1,
        )
        adapter = adapter.replace("vec3f_normalize( s_normalPtr );", "safe_normalize_render_normal( s_normalPtr );")
    # These commands encode six and twelve arguments respectively. Skipping
    # one extra word desynchronizes the command stream and hangs the renderer.
    adapter = adapter.replace(
        'case GFXCMD_SetPrimColor:\n                for (int i = 0; i < 7; i++) ptr++;',
        'case GFXCMD_SetPrimColor:\n                for (int i = 0; i < 6; i++) ptr++;',
    ).replace(
        'case GFXCMD_SetTile:\n                for (int i = 0; i < 13; i++) ptr++;',
        'case GFXCMD_SetTile:\n                for (int i = 0; i < 12; i++) ptr++;',
    )
    adapter = re.sub(
        r'\s*if \(s_outBuffers->numTrianglesUsed >= 213 && s_outBuffers->numTrianglesUsed <= 216\) \{.*?\n\s*\}\n',
        '\n', adapter, flags=re.DOTALL,
    )
    # Luigi's 32-pixel images sit 16 pixels into their 64-pixel atlas slots.
    # The rest of each slot repeats the last edge or corner texel. Keep the
    # source UVs unchanged so the decal geometry can extend past 0..31.
    old_clamp = (
        '    if (s_textureIndex >= luigi_texture_l_logo && s_textureIndex <= luigi_texture_mustache) {\n'
        '        const float half_u = 0.5f / s_texWidth;\n'
        '        const float half_v = 0.5f / s_texHeight;\n'
        '        u = fminf(fmaxf(u, half_u), 1.0f - half_u);\n'
        '        v = fminf(fmaxf(v, half_v), 1.0f - half_v);\n'
        '    }\n\n'
    )
    adapter = adapter.replace(old_clamp, '')
    old_uv = (
        '    atlas_uv_out[0] = u * s_texWidth / 64.0f / (float)NUM_USED_TEXTURES + (float)s_textureIndex / (float)NUM_USED_TEXTURES;\n'
        '    atlas_uv_out[1] = v * s_texHeight / 64.0f;'
    )
    new_uv = (
        '    const float border = (s_textureIndex >= luigi_texture_l_logo && s_textureIndex <= luigi_texture_mustache) ? 16.0f : 0.0f;\n'
        '    atlas_uv_out[0] = (u * s_texWidth + border) / 64.0f / (float)NUM_USED_TEXTURES + (float)s_textureIndex / (float)NUM_USED_TEXTURES;\n'
        '    atlas_uv_out[1] = (v * s_texHeight + border) / 64.0f;'
    )
    if new_uv not in adapter:
        if old_uv not in adapter:
            raise ValueError('Could not find Fast3D atlas UV conversion')
        adapter = adapter.replace(old_uv, new_uv, 1)
    adapter_path.write_text(adapter)
    # Coop Deluxe display lists pass expressions such as vertex_array + 16.
    # The stock macro casts before addition, turning that into a 16-byte
    # offset instead of a 16-vertex offset and producing enormous triangles.
    macros_path = native / "src/gfx_macros.h"
    macros = macros_path.read_text().replace("(intptr_t)v, n, v0", "(intptr_t)(v), n, v0")
    macros_path.write_text(macros)
    model = (SOURCE / "model.inc.c").read_text()
    mario = mario_source.read_text()
    model = model.replace('#include "pc/rom_assets.h"', '')
    model = model.replace('#include "actors/mario/mario_externs.h"', '')
    model = re.sub(r"^#define luigi_texture_\w+\s+mario_texture_\w+\s*$", "", model, flags=re.MULTILINE)
    model = re.sub(
        r'ALIGNED8 const Texture luigi_texture_\w+\[\] = \{\s*#include "actors/luigi/[^\"]+"\s*\};',
        '', model,
    )
    texture_aliases = {
        "luigi_texture_metal_shade": "mario_texture_metal",
        "luigi_texture_metal_light": "mario_texture_metal",
        "luigi_texture_yellow_button": "mario_texture_yellow_button",
        "luigi_texture_eyes_front": "mario_texture_eyes_front",
        "luigi_texture_eyes_half_closed": "mario_texture_eyes_half_closed",
        "luigi_texture_eyes_closed": "mario_texture_eyes_closed",
        "luigi_texture_eyes_left": "mario_texture_eyes_front",
        "luigi_texture_eyes_right": "mario_texture_eyes_front",
        "luigi_texture_eyes_up": "mario_texture_eyes_front",
        "luigi_texture_eyes_down": "mario_texture_eyes_front",
        "luigi_texture_eyes_dead": "mario_texture_eyes_dead",
        "luigi_texture_wings_half_1": "mario_texture_wings_half_1",
        "luigi_texture_wings_half_2": "mario_texture_wings_half_2",
        "luigi_texture_metal_wings_half_1_shade": "mario_texture_metal_wings_half_1",
        "luigi_texture_metal_wings_half_1_light": "mario_texture_metal_wings_half_1",
        "luigi_texture_metal_wings_half_2_shade": "mario_texture_metal_wings_half_2",
        "luigi_texture_metal_wings_half_2_light": "mario_texture_metal_wings_half_2",
    }
    for alias, texture in texture_aliases.items():
        model = f"#define {alias} {texture}\n" + model

    def replace_rom_vertices(match: re.Match[str]) -> str:
        name = match.group(1)
        mario_name = name.replace("luigi_", "mario_", 1).replace("_l_logo_", "_m_logo_")
        found = re.search(
            r'static const Vtx ' + mario_name + r'\[\] = \{.*?\n\};',
            mario, re.DOTALL,
        )
        if not found:
            raise ValueError(f"Missing source vertices for {name}")
        return found.group().replace(mario_name, name, 1)

    model = re.sub(
        r'ROM_ASSET_LOAD_VTX\((luigi_\w+),[^;]*;', replace_rom_vertices, model,
    )
    preamble = '''
#include "../../load_tex_data.h"
#include "../../gfx_macros.h"

// Luigi

#define LUIGI_LIGHT_PANTS luigi_blue_lights_group
#define LUIGI_LIGHT_SHIRT luigi_green_lights_group
#define LUIGI_LIGHT_GLOVES luigi_white_lights_group
#define LUIGI_LIGHT_CAP luigi_green_lights_group
#define LUIGI_LIGHT_SKIN luigi_beige_lights_group
#define LUIGI_LIGHT_SHOES luigi_brown1_lights_group
#define LUIGI_LIGHT_HAIR luigi_brown2_lights_group
#define gsSPCopyLightsPlayerPart(part) gsSPLight(&LUIGI_LIGHT_##part.l, 1), gsSPLight(&LUIGI_LIGHT_##part.a, 2)
'''
    model = model.replace('// Luigi\n', '// Luigi\n' + preamble, 1)
    for index, name in enumerate(CUSTOM_TEXTURES, 11):
        model = f"#define luigi_texture_{name} {index}\n" + model
    for old in ("mario_texture_metal_shade", "mario_texture_metal_light"):
        model = model.replace(old, "mario_texture_metal")
    for suffix in ("half_1", "half_2"):
        for shade in ("shade", "light"):
            model = model.replace(
                f"mario_texture_metal_wings_{suffix}_{shade}",
                f"mario_texture_metal_wings_{suffix}",
            )
    (target / "luigi_model.inc").write_text(model)

    symbols = re.findall(r'^const Gfx (luigi_\w+)\[\]', model, re.MULTILINE)
    (target / "luigi_model.inc.h").write_text(
        '#pragma once\n#include "../include/types.h"\n#include "../include/PR/gbi.h"\n'
        + ''.join(f'extern const Gfx {symbol}[];\n' for symbol in symbols)
    )

    geo = (SOURCE / "geo.inc.c").read_text()
    geo = geo.replace(
        '#include "geo_header.h"',
        '#include "../include/sm64.h"\n#include "../include/types.h"\n'
        '#include "../include/geo_commands.h"\n#include "../game/rendering_graph_node.h"\n'
        '#include "../shim.h"\n#include "../game/object_stuff.h"\n'
        '#include "../game/behavior_actions.h"\n#include "luigi_model.inc.h"\n'
        '#define SHADOW_CIRCLE_PLAYER 99',
    )
    geo = re.sub(r'^.*GEO_ASM\([^\n]*geo_mario_set_player_colors\),\s*\n', '', geo, flags=re.MULTILINE)
    geo += '''
const GeoLayout luigi_geo_libsm64[] = {
   GEO_SHADOW(SHADOW_CIRCLE_PLAYER, 0xB4, 100),
   GEO_OPEN_NODE(),
      GEO_ZBUFFER(1),
      GEO_OPEN_NODE(),
         GEO_SCALE(0x00, 16384),
         GEO_OPEN_NODE(),
            GEO_ASM(0, geo_mirror_mario_backface_culling),
            GEO_ASM(0, geo_mirror_mario_set_alpha),
            GEO_BRANCH(1, luigi_geo_load_body),
            GEO_ASM(1, geo_mirror_mario_backface_culling),
         GEO_CLOSE_NODE(),
      GEO_CLOSE_NODE(),
   GEO_CLOSE_NODE(),
   GEO_END(),
};
void *luigi_geo_ptr = (void*)luigi_geo_libsm64;
'''
    (target / "luigi_geo.inc").write_text(geo)

    # Keep Luigi inside the upstream importer’s two compiled translation units.
    for filename, include in (("model.inc.c", "luigi_model.inc"), ("geo.inc.c", "luigi_geo.inc")):
        path = target / filename
        content = "\n".join(
            line for line in path.read_text().splitlines()
            if not (line.startswith('#include "') and "luigi_" in line)
        )
        path.write_text(content + f'\n#include "{include}"\n')
    for legacy in (target / "luigi_model.inc.c", target / "luigi_geo.inc.c"):
        legacy.unlink(missing_ok=True)

    tex_header = native / "src/load_tex_data.h"
    header = tex_header.read_text()
    header = re.sub(r"#define NUM_MARIO_TEXTURES \d+", "#define NUM_MARIO_TEXTURES 11", header)
    header = re.sub(r"#define NUM_USED_TEXTURES \d+", "#define NUM_USED_TEXTURES 18", header)
    header = re.sub(
        r"enum MarioTextures\n\{.*?\n\};",
        '''enum MarioTextures
{
    mario_texture_metal = 0, mario_texture_yellow_button, mario_texture_m_logo,
    mario_texture_hair_sideburn, mario_texture_mustache, mario_texture_eyes_front,
    mario_texture_eyes_half_closed, mario_texture_eyes_closed, mario_texture_eyes_dead,
    mario_texture_wings_half_1, mario_texture_wings_half_2,
    luigi_texture_l_logo = 11, luigi_texture_l_blend, luigi_texture_l_cap,
    luigi_texture_hair_sideburn, luigi_texture_add_sideburn,
    luigi_texture_skin_sideburn, luigi_texture_mustache,
    mario_texture_metal_wings_half_1 = -99, mario_texture_metal_wings_half_2,
    mario_texture_eyes_closed_unused1, mario_texture_eyes_closed_unused2,
    mario_texture_eyes_right, mario_texture_eyes_left, mario_texture_eyes_up, mario_texture_eyes_down
};''', header, count=1, flags=re.DOTALL,
    )
    header = re.sub(r"static const int mario_tex_offsets\[NUM_MARIO_TEXTURES\] = \{.*?\};", "static const int mario_tex_offsets[NUM_MARIO_TEXTURES] = { 144, 4240, 6288, 8336, 10384, 12432, 14480, 16528, 30864, 32912, 37008 };", header, count=1)
    header = re.sub(r"static const int mario_tex_widths\s*\[NUM_USED_TEXTURES\] = \{.*?\};", "static const int mario_tex_widths[NUM_USED_TEXTURES] = { 64, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32 };", header, count=1)
    header = re.sub(r"static const int mario_tex_heights\[NUM_USED_TEXTURES\] = \{.*?\};", "static const int mario_tex_heights[NUM_USED_TEXTURES] = { 32, 32, 32, 32, 32, 32, 32, 32, 64, 64, 64, 32, 32, 32, 32, 32, 32, 32 };", header, count=1)
    tex_header.write_text(header)

    # Select Luigi's geo before libsm64 creates its shared Mario geo tree.
    native_c = native / "src/libsm64.c"
    source_c = native_c.read_text()
    if "extern void *luigi_geo_ptr;" not in source_c:
        source_c = source_c.replace(
            '#include "decomp/mario/geo.inc.h"',
            '#include "decomp/mario/geo.inc.h"\nextern void *luigi_geo_ptr;', 1,
        )
    if "static bool s_use_luigi_model = false;" not in source_c:
        source_c = source_c.replace(
            "static bool s_init_one_mario = false;",
            "static bool s_init_one_mario = false;\nstatic bool s_use_luigi_model = false;", 1,
        )
    source_c = source_c.replace(
        "process_geo_layout( s_mario_geo_pool, mario_geo_ptr )",
        "process_geo_layout( s_mario_geo_pool, s_use_luigi_model ? luigi_geo_ptr : mario_geo_ptr )",
    )
    if "SM64_LIB_FN void sm64_set_use_luigi_model" not in source_c:
        anchor = "SM64_LIB_FN void sm64_stop_all_music(void)"
        source_c = source_c.replace(
            anchor,
            "SM64_LIB_FN void sm64_set_use_luigi_model(bool useLuigi)\n{\n    if (s_use_luigi_model == useLuigi) return;\n    s_use_luigi_model = useLuigi;\n    if (s_init_one_mario) {\n        alloc_only_pool_free(s_mario_geo_pool);\n        s_mario_geo_pool = alloc_only_pool_init();\n        s_mario_graph_node = process_geo_layout(s_mario_geo_pool, useLuigi ? luigi_geo_ptr : mario_geo_ptr);\n    }\n}\n\n" + anchor,
            1,
        )
    native_c.write_text(source_c)

    native_h = native / "src/libsm64.h"
    header_c = native_h.read_text()
    if "sm64_set_use_luigi_model" not in header_c:
        header_c = header_c.replace(
            "extern SM64_LIB_FN void sm64_set_music_channel_volume(uint8_t player, uint8_t channel, uint8_t volume, uint16_t fadeTimer);",
            "extern SM64_LIB_FN void sm64_set_music_channel_volume(uint8_t player, uint8_t channel, uint8_t volume, uint16_t fadeTimer);\nextern SM64_LIB_FN void sm64_set_use_luigi_model(bool useLuigi);",
            1,
        )
    native_h.write_text(header_c)

    binding = native.parent
    binding_hpp = binding / "src/libsm64.hpp"
    header_cpp = binding_hpp.read_text()
    if "void set_use_luigi_model(bool p_enabled);" not in header_cpp:
        header_cpp = header_cpp.replace(
            "void set_music_channel_volume(SeqPlayer p_player, int32_t p_channel, double p_volume, double p_fade_time = 0.0);",
            "void set_music_channel_volume(SeqPlayer p_player, int32_t p_channel, double p_volume, double p_fade_time = 0.0);\n\tvoid set_use_luigi_model(bool p_enabled);",
            1,
        )
    binding_hpp.write_text(header_cpp)

    binding_cpp = binding / "src/libsm64.cpp"
    cpp = binding_cpp.read_text()
    if "void LibSM64::set_use_luigi_model" not in cpp:
        anchor = "void LibSM64::stop_all_music() {"
        cpp = cpp.replace(
            anchor,
            "void LibSM64::set_use_luigi_model(bool p_enabled) {\n\tsm64_set_use_luigi_model(p_enabled);\n}\n\n" + anchor,
            1,
        )
    bind_anchor = '\tgodot::ClassDB::bind_method(godot::D_METHOD("stop_all_music"), &LibSM64::stop_all_music);'
    if 'D_METHOD("set_use_luigi_model"' not in cpp:
        cpp = cpp.replace(
            bind_anchor,
            '\tgodot::ClassDB::bind_method(godot::D_METHOD("set_use_luigi_model", "enabled"), &LibSM64::set_use_luigi_model);\n' + bind_anchor,
            1,
        )
    binding_cpp.write_text(cpp)

if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: prepare_coopdx_luigi_fast3d.py <libsm64 source directory> <vanilla Mario model.inc.c>")
    prepare(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())
