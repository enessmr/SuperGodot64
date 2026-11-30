"""Run with Blender on the Coop Deluxe Luigi character template .blend file.

blender -b --factory-startup --threads 1 'Luigi Coop Model Template.blend' \
    --python tools/export_coopdx_luigi.py
"""

import bpy
import bmesh
from pathlib import Path


OUTPUT = Path(__file__).resolve().parents[1] / 'assets/characters/coopdx_luigi/luigi.glb'
ARMATURE = bpy.data.objects['Luigi']
MESH = bpy.data.objects['Luigi Mesh']

for obj in list(bpy.data.objects):
    if obj not in (ARMATURE, MESH):
        bpy.data.objects.remove(obj, do_unlink=True)

for modifier in list(MESH.modifiers):
    if modifier.type != 'ARMATURE':
        MESH.modifiers.remove(modifier)

# The template draws the emblem and sideburn polygons exactly on top of solid
# cap/skin polygons. Opaque baked decals cannot share that depth: the two
# surfaces z-fight and their lighting appears to change as the camera moves.
# Keep the textured surface and remove only its exact covered twin.
mesh = MESH.data
covered_by_decal = {'Logo': 'Cap', 'Sideburns': 'Skin'}
base_polygons = {}
for polygon in mesh.polygons:
    material_name = mesh.materials[polygon.material_index].name
    if not material_name.startswith(tuple(covered_by_decal.values())):
        continue
    shape = tuple(sorted(
        tuple(round(component, 5) for component in mesh.vertices[index].co)
        for index in polygon.vertices
    ))
    base_polygons[(material_name.split(' ', 1)[0], shape)] = polygon.index

covered_indices = set()
for polygon in mesh.polygons:
    material_name = mesh.materials[polygon.material_index].name
    decal = next((name for name in covered_by_decal if material_name.startswith(name)), None)
    if decal is None:
        continue
    shape = tuple(sorted(
        tuple(round(component, 5) for component in mesh.vertices[index].co)
        for index in polygon.vertices
    ))
    covered_index = base_polygons.get((covered_by_decal[decal], shape))
    if covered_index is not None:
        covered_indices.add(covered_index)

if covered_indices:
    editable = bmesh.new()
    editable.from_mesh(mesh)
    editable.faces.ensure_lookup_table()
    bmesh.ops.delete(
        editable,
        geom=[editable.faces[index] for index in covered_indices],
        context='FACES',
    )
    editable.to_mesh(mesh)
    editable.free()
    mesh.update()

COLORS = {
    'Pants': (0.02, 0.08, 0.75, 1),
    'Buttons': (1.0, 0.72, 0.0, 1),
    'Shirt': (0.01, 0.72, 0.02, 1),
    'Cap': (0.01, 0.65, 0.02, 1),
    'Gloves': (0.95, 0.95, 0.95, 1),
    'Shoes': (0.29, 0.07, 0.03, 1),
    'Skin': (1.0, 0.68, 0.48, 1),
    'Hair': (0.25, 0.06, 0.02, 1),
    'Sideburns': (0.25, 0.06, 0.02, 1),
    'Mustache': (0.13, 0.025, 0.01, 1),
    'Logo': (1.0, 1.0, 1.0, 1),
    'Open Eyes': (1.0, 1.0, 1.0, 1),
    'Wing': (1.0, 1.0, 1.0, 1),
}
TEXTURES = {
    'Buttons': 'mario_overalls_button.rgba16.png',
    'Logo': 'custom_luigi_logo.rgba16.png',
    'Open Eyes': 'mario_eyes_center.rgba16.png',
    'Sideburns': 'custom_luigi_sideburn.rgba32.png',
    'Mustache': 'custom_luigi_mustache',
    'Wing Base': 'wing1.png',
    'Wing Tip': 'wing 2.png',
}

# These face and emblem polygons replace the underlying skin/cap polygons.
# Leaving their source alpha transparent exposes the level behind Luigi.
# Bake each decal against the color that should be under it, so the exported
# surface is opaque and works correctly with the depth buffer.
DECAL_BACKGROUNDS = {
    'Logo': COLORS['Cap'],
    'Open Eyes': COLORS['Skin'],
    'Mustache': COLORS['Skin'],
    'Sideburns': COLORS['Skin'],
}
DECAL_TINTS = {
    'Sideburns': COLORS['Hair'],
}


def srgb_color(linear_color):
    return tuple(
        value * 12.92 if value <= 0.0031308
        else 1.055 * value ** (1.0 / 2.4) - 0.055
        for value in linear_color[:3]
    )


def baked_decal(image, name, background, tint):
    baked = bpy.data.images.new(
        f'{name} opaque', width=image.size[0], height=image.size[1], alpha=True
    )
    source = list(image.pixels)
    background = srgb_color(background)
    tint = srgb_color(tint)
    pixels = []
    for offset in range(0, len(source), 4):
        opacity = source[offset + 3]
        for channel in range(3):
            pixels.append(
                source[offset + channel] * tint[channel] * opacity
                + background[channel] * (1.0 - opacity)
            )
        pixels.append(1.0)
    baked.pixels.foreach_set(pixels)
    baked.pack()
    return baked


def baked_logo(circle_image, letter_image):
    baked = bpy.data.images.new(
        'Luigi L emblem opaque',
        width=circle_image.size[0], height=circle_image.size[1], alpha=True,
    )
    circle = list(circle_image.pixels)
    letter = list(letter_image.pixels)
    cap = srgb_color(COLORS['Cap'])
    pixels = []
    for offset in range(0, len(circle), 4):
        inside = circle[offset + 3]
        for channel in range(3):
            # The template stores the white disc and the dark L separately.
            # Use the L as a mask for the cap's green within the white disc.
            letter_white = letter[offset + channel]
            disc_color = cap[channel] * (1.0 - letter_white) + letter_white
            pixels.append(disc_color * inside + cap[channel] * (1.0 - inside))
        pixels.append(1.0)
    baked.pixels.foreach_set(pixels)
    baked.pack()
    return baked

for material in MESH.data.materials:
    if material is None:
        continue
    material.use_nodes = True
    nodes = material.node_tree.nodes
    nodes.clear()
    output = nodes.new('ShaderNodeOutputMaterial')
    shader = nodes.new('ShaderNodeBsdfPrincipled')
    material.node_tree.links.new(shader.outputs['BSDF'], output.inputs['Surface'])
    prefix = next((name for name in COLORS if material.name.startswith(name)), None)
    shader.inputs['Base Color'].default_value = COLORS.get(prefix, (1, 1, 1, 1))
    shader.inputs['Roughness'].default_value = 0.8
    texture_kind = next((name for name in TEXTURES if material.name.startswith(name)), None)
    image_name = TEXTURES.get(texture_kind)
    if image_name and image_name in bpy.data.images:
        texture = nodes.new('ShaderNodeTexImage')
        texture.extension = 'EXTEND'
        source_image = bpy.data.images[image_name]
        if texture_kind == 'Logo':
            source_image = baked_logo(
                source_image, bpy.data.images['custom_luigi_logo_blend.rgba16.png']
            )
        elif texture_kind in DECAL_BACKGROUNDS:
            source_image = baked_decal(
                source_image, texture_kind,
                DECAL_BACKGROUNDS[texture_kind],
                DECAL_TINTS.get(texture_kind, (1.0, 1.0, 1.0, 1.0)),
            )
        texture.image = source_image
        material.node_tree.links.new(texture.outputs['Color'], shader.inputs['Base Color'])
        if texture_kind and texture_kind.startswith('Wing'):
            material.node_tree.links.new(texture.outputs['Alpha'], shader.inputs['Alpha'])

bpy.context.scene.render.fps = 30
for obj in bpy.context.selected_objects:
    obj.select_set(False)
ARMATURE.select_set(True)
MESH.select_set(True)
bpy.context.view_layer.objects.active = ARMATURE
OUTPUT.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.export_scene.gltf(
    filepath=str(OUTPUT),
    export_format='GLB',
    use_selection=True,
    export_animations=True,
    export_animation_mode='ACTIONS',
    export_bake_animation=False,
    export_morph=False,
    export_skins=True,
    export_force_sampling=True,
    export_optimize_animation_size=True,
)
print('EXPORTED', OUTPUT, OUTPUT.stat().st_size)
