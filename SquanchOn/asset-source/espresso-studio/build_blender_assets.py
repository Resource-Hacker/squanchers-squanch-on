#!/usr/bin/env python3
"""
SquanchOn Espresso & Brass Studio — Blender 5.3 Cycles PBR 3D UI Asset Pipeline.

Renders physically-based 3D UI hardware using real CC0 Poly Haven scanned PBR
textures (black_walnut_veneer_01, metal_plate_02), anisotropic brushed antique
brass with AO-crevice patina, matte-black anodized aluminum bevels, studio
softbox reflection lighting, and Cycles shadow-catcher ambient occlusion.

Usage:
    blender -b --factory-startup --python build_blender_assets.py
"""

import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector, Matrix

PBR_DIR = "/home/wissenschafter/.cache/espresso-studio-pbr"
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ADDON_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
OUT_BORDERS = os.path.join(ADDON_DIR, "media", "borders")
OUT_TEXTURES = os.path.join(ADDON_DIR, "media", "textures")
RENDER_TMP = "/home/wissenschafter/.gemini/antigravity-cli/brain/d15ef08c-d501-4dec-97b1-002bae329535/scratch/blender-renders"

os.makedirs(OUT_BORDERS, exist_ok=True)
os.makedirs(OUT_TEXTURES, exist_ok=True)
os.makedirs(RENDER_TMP, exist_ok=True)


# ---------------------------------------------------------------------------
# Scene, Studio World & 3-Point Lighting Rig
# ---------------------------------------------------------------------------

def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 64
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 6
    scene.cycles.diffuse_bounces = 3
    scene.cycles.glossy_bounces = 4
    scene.cycles.transparent_max_bounces = 4
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    # Balanced sRGB studio exposure
    scene.view_settings.exposure = 0.25
    scene.view_settings.gamma = 1.0
    setup_world(scene)
    return scene


def setup_world(scene):
    """Studio reflection dome with warm specular softbox bands invisible to camera.
    Metallic brass/anodized surfaces need directional reflection cards to read as real metal."""
    world = bpy.data.worlds.new("EspressoStudioWorld")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg_cam = nt.nodes.new("ShaderNodeBackground")
    bg_cam.inputs["Color"].default_value = (0.0, 0.0, 0.0, 1.0)
    bg_cam.inputs["Strength"].default_value = 0.0

    bg_env = nt.nodes.new("ShaderNodeBackground")
    bg_env.inputs["Strength"].default_value = 1.35

    lp = nt.nodes.new("ShaderNodeLightPath")
    mix = nt.nodes.new("ShaderNodeMixShader")

    tex_coord = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tex_coord.outputs["Generated"], sep.inputs["Vector"])

    # Combine directional softbox gradient along X and Y + Z height for rich metallic highlights
    comb = nt.nodes.new("ShaderNodeMath")
    comb.operation = "ADD"
    mul_x = nt.nodes.new("ShaderNodeMath")
    mul_x.operation = "MULTIPLY"
    mul_x.inputs[1].default_value = -0.35
    nt.links.new(sep.outputs["X"], mul_x.inputs[0])

    mul_y = nt.nodes.new("ShaderNodeMath")
    mul_y.operation = "MULTIPLY"
    mul_y.inputs[1].default_value = 0.45
    nt.links.new(sep.outputs["Y"], mul_y.inputs[0])

    nt.links.new(mul_x.outputs["Value"], comb.inputs[0])
    nt.links.new(mul_y.outputs["Value"], comb.inputs[1])

    add_z = nt.nodes.new("ShaderNodeMath")
    add_z.operation = "ADD"
    nt.links.new(comb.outputs["Value"], add_z.inputs[0])
    nt.links.new(sep.outputs["Z"], add_z.inputs[1])

    # Color ramp creates distinct studio reflection strips (dark surround -> warm specular card -> bright core)
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    cr = ramp.color_ramp
    cr.interpolation = "B_SPLINE"
    cr.elements[0].position = 0.05
    cr.elements[0].color = (0.06, 0.05, 0.045, 1.0)
    cr.elements[1].position = 0.36
    cr.elements[1].color = (0.30, 0.25, 0.19, 1.0)
    e2 = cr.elements.new(0.55)
    e2.color = (1.00, 0.92, 0.78, 1.0)
    e3 = cr.elements.new(0.72)
    e3.color = (0.28, 0.24, 0.20, 1.0)
    e4 = cr.elements.new(0.92)
    e4.color = (0.85, 0.78, 0.66, 1.0)

    nt.links.new(add_z.outputs["Value"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bg_env.inputs["Color"])

    nt.links.new(lp.outputs["Is Camera Ray"], mix.inputs["Fac"])
    nt.links.new(bg_env.outputs["Background"], mix.inputs[1])
    nt.links.new(bg_cam.outputs["Background"], mix.inputs[2])
    nt.links.new(mix.outputs["Shader"], out.inputs["Surface"])


def setup_camera_and_lights(scene, ortho_scale, res_x, res_y, center=(0.0, 0.0), scale_lights=1.0):
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y

    cam_data = bpy.data.cameras.new("OrthoCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = ortho_scale
    cam_data.clip_start = 0.1
    cam_data.clip_end = 500.0
    cam_obj = bpy.data.objects.new("OrthoCam", cam_data)
    scene.collection.objects.link(cam_obj)
    cam_obj.location = (center[0], center[1], 40.0)
    cam_obj.rotation_euler = (0.0, 0.0, 0.0)
    scene.camera = cam_obj

    S = ortho_scale / 55.0 * scale_lights

    def add_area(name, loc, rot_deg, energy, size_x, size_y, color):
        ldata = bpy.data.lights.new(name, type="AREA")
        ldata.shape = "RECTANGLE"
        ldata.energy = energy * (S * S)
        ldata.size = size_x * S
        ldata.size_y = size_y * S
        ldata.color = color
        lobj = bpy.data.objects.new(name, ldata)
        scene.collection.objects.link(lobj)
        lobj.location = (center[0] + loc[0] * S, center[1] + loc[1] * S, loc[2] * S)
        lobj.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        return lobj

    # 1. Warm ivory top-left studio key light (sculpts top & left bevels cleanly)
    add_area("KeyLight", (-22.0, 26.0, 34.0), (36.0, -28.0, 0.0), 4200.0, 26.0, 22.0, (1.00, 0.96, 0.89))
    # 2. Warm champagne right-upper rim kicker (gives crisp machined specular edge on opposite bevels)
    add_area("RimLight", (28.0, 14.0, 18.0), (22.0, 48.0, 0.0), 1900.0, 20.0, 14.0, (1.00, 0.88, 0.70))
    # 3. Overhead soft diffuse fill (keeps wood pores & dark bronze readable without washing contrast)
    add_area("TopFill", (0.0, 4.0, 42.0), (5.0, 0.0, 0.0), 950.0, 50.0, 50.0, (0.96, 0.94, 0.92))
    # 4. Subtle lower bounce so bottom chamfers keep rich dark-brown/bronze edge definition
    add_area("BottomBounce", (4.0, -30.0, 16.0), (-52.0, 8.0, 0.0), 720.0, 36.0, 12.0, (0.95, 0.85, 0.72))

    return cam_obj


def add_shadow_catcher(scene, size_x, size_y, center=(0.0, 0.0), z=0.0):
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=0.5)
    for v in bm.verts:
        v.co.x = v.co.x * size_x + center[0]
        v.co.y = v.co.y * size_y + center[1]
        v.co.z = z
    mesh = bpy.data.meshes.new("ShadowCatcher")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("ShadowCatcher", mesh)
    scene.collection.objects.link(obj)
    obj.is_shadow_catcher = True

    mat = bpy.data.materials.new("Mat_ShadowCatcher")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.05, 0.04, 0.035, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.95
    obj.data.materials.append(mat)
    return obj


# ---------------------------------------------------------------------------
# Physically-Based Material Library (CC0 Poly Haven + AO Crevice Patina)
# ---------------------------------------------------------------------------

def load_image(rel_path, colorspace="sRGB"):
    path = os.path.join(PBR_DIR, rel_path)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def make_espresso_walnut_material(name="Mat_EspressoWalnut", rotate_90=False, scale=(0.055, 0.14, 1.0)):
    """Real CC0 Black Walnut Veneer PBR color-graded to dark ASUS ProArt smoked espresso walnut."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Specular IOR Level"].default_value = 0.52
    bsdf.inputs["Coat Weight"].default_value = 0.24
    bsdf.inputs["Coat Roughness"].default_value = 0.24

    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = scale
    if rotate_90:
        mp.inputs["Rotation"].default_value = (0.0, 0.0, math.radians(90.0))
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])

    # Real CC0 scanned walnut Diffuse
    tex_diff = nt.nodes.new("ShaderNodeTexImage")
    tex_diff.image = load_image("black_walnut_veneer_01/Diffuse.jpg", "sRGB")
    nt.links.new(mp.outputs["Vector"], tex_diff.inputs["Vector"])

    # Increase natural grain contrast + dark smoked espresso stain (warm dark brown, ZERO redness)
    bc = nt.nodes.new("ShaderNodeBrightContrast")
    bc.inputs["Bright"].default_value = -0.10
    bc.inputs["Contrast"].default_value = 0.26
    nt.links.new(tex_diff.outputs["Color"], bc.inputs["Color"])

    stain = nt.nodes.new("ShaderNodeMix")
    stain.data_type = "RGBA"
    stain.blend_type = "MULTIPLY"
    stain.inputs["Factor"].default_value = 1.0
    # Smoked dark espresso walnut linear RGB (rich chocolate-brown, balanced warm/neutral)
    stain.inputs["B"].default_value = (0.145, 0.072, 0.036, 1.0)
    nt.links.new(bc.outputs["Color"], stain.inputs["A"])

    # Crevice AO darkening so miter seams and bevel bases gain natural depth
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 16
    ao.inputs["Distance"].default_value = 1.6
    nt.links.new(stain.outputs["Result"], ao.inputs["Color"])

    ao_mix = nt.nodes.new("ShaderNodeMix")
    ao_mix.data_type = "RGBA"
    ao_mix.blend_type = "MULTIPLY"
    ao_mix.inputs["Factor"].default_value = 0.65
    nt.links.new(stain.outputs["Result"], ao_mix.inputs["A"])
    nt.links.new(ao.outputs["AO"], ao_mix.inputs["B"])
    nt.links.new(ao_mix.outputs["Result"], bsdf.inputs["Base Color"])

    # Real CC0 scanned walnut Roughness -> satin hand-rubbed oil finish (0.28..0.52)
    tex_rough = nt.nodes.new("ShaderNodeTexImage")
    tex_rough.image = load_image("black_walnut_veneer_01/Rough.png", "Non-Color")
    nt.links.new(mp.outputs["Vector"], tex_rough.inputs["Vector"])

    rmap = nt.nodes.new("ShaderNodeMapRange")
    rmap.inputs["From Min"].default_value = 0.0
    rmap.inputs["From Max"].default_value = 1.0
    rmap.inputs["To Min"].default_value = 0.26
    rmap.inputs["To Max"].default_value = 0.56
    nt.links.new(tex_rough.outputs["Color"], rmap.inputs["Value"])
    nt.links.new(rmap.outputs["Result"], bsdf.inputs["Roughness"])

    # Real CC0 scanned walnut Normal map
    tex_nor = nt.nodes.new("ShaderNodeTexImage")
    tex_nor.image = load_image("black_walnut_veneer_01/nor_gl.png", "Non-Color")
    nt.links.new(mp.outputs["Vector"], tex_nor.inputs["Vector"])

    nnode = nt.nodes.new("ShaderNodeNormalMap")
    nnode.inputs["Strength"].default_value = 0.72
    nt.links.new(tex_nor.outputs["Color"], nnode.inputs["Color"])
    nt.links.new(nnode.outputs["Normal"], bsdf.inputs["Normal"])

    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_anodized_black_material(name="Mat_AnodizedBlack", brightness=1.0, roughness=0.35):
    """Matte bead-blasted black anodized aluminum (ASUS ProArt chassis metal)."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = 0.78
    bsdf.inputs["Specular IOR Level"].default_value = 0.55

    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (0.16, 0.16, 0.16)
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])

    tex_rough = nt.nodes.new("ShaderNodeTexImage")
    tex_rough.image = load_image("metal_plate_02/Rough.png", "Non-Color")
    nt.links.new(mp.outputs["Vector"], tex_rough.inputs["Vector"])

    rmap = nt.nodes.new("ShaderNodeMapRange")
    rmap.inputs["To Min"].default_value = max(0.18, roughness - 0.08)
    rmap.inputs["To Max"].default_value = min(0.65, roughness + 0.10)
    nt.links.new(tex_rough.outputs["Color"], rmap.inputs["Value"])
    nt.links.new(rmap.outputs["Result"], bsdf.inputs["Roughness"])

    # Subtle dark bead-blast bump
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 18.0
    noise.inputs["Detail"].default_value = 8.0
    nt.links.new(tc.outputs["Object"], noise.inputs["Vector"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.05
    bump.inputs["Distance"].default_value = 0.08
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    # AO darkening in inner crevices
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 16
    ao.inputs["Distance"].default_value = 1.5
    base_col = (0.022 * brightness, 0.020 * brightness, 0.021 * brightness, 1.0)
    ao.inputs["Color"].default_value = base_col

    ao_mix = nt.nodes.new("ShaderNodeMix")
    ao_mix.data_type = "RGBA"
    ao_mix.blend_type = "MULTIPLY"
    ao_mix.inputs["Factor"].default_value = 0.55
    ao_mix.inputs["A"].default_value = base_col
    nt.links.new(ao.outputs["AO"], ao_mix.inputs["B"])
    nt.links.new(ao_mix.outputs["Result"], bsdf.inputs["Base Color"])

    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_antique_brass_material(name="Mat_AntiqueBrass", dark_factor=1.0, brush_axis="X"):
    """Anisotropic brushed burnished dark antique brass with AO oxidized bronze crevices."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = 0.96
    bsdf.inputs["Anisotropic"].default_value = 0.45
    bsdf.inputs["Coat Weight"].default_value = 0.08
    bsdf.inputs["Coat Roughness"].default_value = 0.22

    tc = nt.nodes.new("ShaderNodeTexCoord")

    # Directional brushed grain
    mp_brush = nt.nodes.new("ShaderNodeMapping")
    if brush_axis == "X":
        mp_brush.inputs["Scale"].default_value = (0.35, 7.5, 1.0)
    else:
        mp_brush.inputs["Scale"].default_value = (7.5, 0.35, 1.0)
    nt.links.new(tc.outputs["Object"], mp_brush.inputs["Vector"])

    noise_brush = nt.nodes.new("ShaderNodeTexNoise")
    noise_brush.inputs["Scale"].default_value = 4.5
    noise_brush.inputs["Detail"].default_value = 10.0
    noise_brush.inputs["Roughness"].default_value = 0.65
    nt.links.new(mp_brush.outputs["Vector"], noise_brush.inputs["Vector"])

    # Real CC0 metal plate patina roughness overlay
    mp_pat = nt.nodes.new("ShaderNodeMapping")
    mp_pat.inputs["Scale"].default_value = (0.14, 0.14, 0.14)
    nt.links.new(tc.outputs["Object"], mp_pat.inputs["Vector"])
    tex_pat = nt.nodes.new("ShaderNodeTexImage")
    tex_pat.image = load_image("metal_plate_02/Rough.png", "Non-Color")
    nt.links.new(mp_pat.outputs["Vector"], tex_pat.inputs["Vector"])

    # Blend brushed + patina roughness (0.20 .. 0.36 -> luxurious satin brushed brass)
    rmix = nt.nodes.new("ShaderNodeMix")
    rmix.data_type = "FLOAT"
    rmix.inputs["Factor"].default_value = 0.35
    nt.links.new(noise_brush.outputs["Fac"], rmix.inputs["A"])
    nt.links.new(tex_pat.outputs["Color"], rmix.inputs["B"])

    rmap = nt.nodes.new("ShaderNodeMapRange")
    rmap.inputs["To Min"].default_value = 0.19
    rmap.inputs["To Max"].default_value = 0.36
    nt.links.new(rmix.outputs["Result"], rmap.inputs["Value"])
    nt.links.new(rmap.outputs["Result"], bsdf.inputs["Roughness"])

    # Fine brushed bump
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.06
    bump.inputs["Distance"].default_value = 0.06
    nt.links.new(noise_brush.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    # AO-driven oxidized bronze darkening in carved crevices & bevel bases!
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 16
    ao.inputs["Distance"].default_value = 1.4

    ao_ramp = nt.nodes.new("ShaderNodeValToRGB")
    cr = ao_ramp.color_ramp
    cr.elements[0].position = 0.25
    cr.elements[0].color = (0.11 * dark_factor, 0.068 * dark_factor, 0.022 * dark_factor, 1.0)  # Deep oxidized bronze
    cr.elements[1].position = 0.88
    cr.elements[1].color = (0.56 * dark_factor, 0.38 * dark_factor, 0.135 * dark_factor, 1.0)   # Rich antique brass
    nt.links.new(ao.outputs["AO"], ao_ramp.inputs["Fac"])

    # Subtle micro tonal variation along brush strokes
    col_var = nt.nodes.new("ShaderNodeMix")
    col_var.data_type = "RGBA"
    col_var.blend_type = "MULTIPLY"
    col_var.inputs["Factor"].default_value = 0.16
    nt.links.new(ao_ramp.outputs["Color"], col_var.inputs["A"])
    nt.links.new(noise_brush.outputs["Color"], col_var.inputs["B"])
    nt.links.new(col_var.outputs["Result"], bsdf.inputs["Base Color"])

    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_dark_bronze_material(name="Mat_DarkBronze"):
    return make_antique_brass_material(name=name, dark_factor=0.38)


def make_satin_bar_material(name="Mat_SatinBar"):
    """Neutral light-silver anisotropic satin metal for tintable WoW StatusBars."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (0.86, 0.86, 0.86, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.22
    bsdf.inputs["Specular IOR Level"].default_value = 0.65
    bsdf.inputs["Coat Weight"].default_value = 0.35
    bsdf.inputs["Coat Roughness"].default_value = 0.16

    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (0.20, 8.0, 1.0)
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])

    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 5.0
    noise.inputs["Detail"].default_value = 8.0
    nt.links.new(mp.outputs["Vector"], noise.inputs["Vector"])

    rmap = nt.nodes.new("ShaderNodeMapRange")
    rmap.inputs["To Min"].default_value = 0.24
    rmap.inputs["To Max"].default_value = 0.36
    nt.links.new(noise.outputs["Fac"], rmap.inputs["Value"])
    nt.links.new(rmap.outputs["Result"], bsdf.inputs["Roughness"])

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.03
    bump.inputs["Distance"].default_value = 0.04
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


# ---------------------------------------------------------------------------
# 3D Geometry Primitives (bmesh + real bevels & extruded chamfers)
# ---------------------------------------------------------------------------

def link_mesh(scene, name, bm, mat, smooth=False):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    if smooth:
        for poly in mesh.polygons:
            poly.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def make_beveled_box(scene, name, x0, y0, x1, y1, z0, z1, mat, bevel=0.12, segments=2):
    """Axis-aligned 3D slab with physically beveled edges."""
    bm = bmesh.new()
    cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co.x = v.co.x * sx + cx
        v.co.y = v.co.y * sy + cy
        v.co.z = v.co.z * sz + cz
    if bevel > 0.0:
        b = min(bevel, sx * 0.42, sy * 0.42, sz * 0.45)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=b, segments=segments, affect="EDGES", clamp_overlap=True)
    return link_mesh(scene, name, bm, mat, smooth=(segments >= 2))


def make_extruded_poly(scene, name, pts_2d, z0, z1, mat, bevel=0.10, segments=2):
    """Extrude a CCW 2D polygon [(x, y), ...] from z0 to z1 with beveled edges."""
    bm = bmesh.new()
    bottom_verts = [bm.verts.new((x, y, z0)) for (x, y) in pts_2d]
    face = bm.faces.new(bottom_verts)
    ret = bmesh.ops.extrude_face_region(bm, geom=[face])
    top_verts = [e for e in ret["geom"] if isinstance(e, bmesh.types.BMVert)]
    for v in top_verts:
        v.co.z = z1
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel > 0.0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=segments, affect="EDGES", clamp_overlap=True)
    return link_mesh(scene, name, bm, mat, smooth=(segments >= 2))


def make_mitered_ring(scene, name_prefix, outer_r, inner_r, z0, z1, mat_horiz, mat_vert,
                      bevel=0.14, segments=2, center=(0.0, 0.0)):
    """Build 4 true 45-degree mitered frame rails (Top, Bottom, Left, Right) around center,
    so wood grain runs parallel along every beam just like real cabinetry."""
    cx, cy = center
    o, i = outer_r, inner_r
    rails = [
        ("Top",    [(-o, o), (-i, i), (i, i), (o, o)],       mat_horiz),
        ("Bottom", [(-o, -o), (o, -o), (i, -i), (-i, -i)],   mat_horiz),
        ("Left",   [(-o, -o), (-i, -i), (-i, i), (-o, o)],   mat_vert),
        ("Right",  [(o, -o), (o, o), (i, i), (i, -i)],       mat_vert),
    ]
    objs = []
    for side, pts, mat in rails:
        shifted = [(x + cx, y + cy) for (x, y) in pts]
        objs.append(make_extruded_poly(scene, f"{name_prefix}_{side}", shifted, z0, z1, mat, bevel=bevel, segments=segments))
    return objs


def make_rivet(scene, name, x, y, z, radius, height, mat):
    """Hemispherical domed brass micro-rivet."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=12, radius=radius)
    for v in bm.verts:
        if v.co.z < 0.0:
            v.co.z = 0.0
        else:
            v.co.z = v.co.z * (height / radius)
        v.co.x += x
        v.co.y += y
        v.co.z += z
    return link_mesh(scene, name, bm, mat, smooth=True)


def make_pyramid_boss(scene, name, x, y, z0, z_peak, half_w, mat, bevel=0.08):
    """4-facet pyramidal diamond corner boss (straight from Kit Sheet #1)."""
    bm = bmesh.new()
    v0 = bm.verts.new((x - half_w, y - half_w, z0))
    v1 = bm.verts.new((x + half_w, y - half_w, z0))
    v2 = bm.verts.new((x + half_w, y + half_w, z0))
    v3 = bm.verts.new((x - half_w, y + half_w, z0))
    vp = bm.verts.new((x, y, z_peak))
    bm.faces.new((v0, v1, vp))
    bm.faces.new((v1, v2, vp))
    bm.faces.new((v2, v3, vp))
    bm.faces.new((v3, v0, vp))
    bm.faces.new((v3, v2, v1, v0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=2, affect="EDGES", clamp_overlap=True)
    return link_mesh(scene, name, bm, mat, smooth=False)


# ---------------------------------------------------------------------------
# Asset 1: Master 55x55 9-Slice Frame Atlas (1024x1024)
# ---------------------------------------------------------------------------

def render_master_atlas():
    """
    Exact 55x55 virtual UV grid centered at (0, 0) -> x,y in [-27.5, +27.5].
    UV coord u in [0..55] maps to world x = u - 27.5, y = 27.5 - v.
    - [0.0..2.0]: strictly transparent
    - [2.0..3.15]: soft Cycles shadow catcher outer AO shadow
    - [3.15..9.0]: solid sculpted 3D frame:
        3.15..3.90: outer chamfered matte-black anodized aluminum lip
        3.90..4.12: recessed groove
        4.12..7.40: thick pillowed mitered dark smoked espresso walnut beam
        7.40..7.62: recessed inner groove
        7.62..8.45: stepped matte-black anodized inner bezel
        8.45..9.00: raised machined brushed antique-brass hairline inner pinstripe
    - [9.0..46.0]: transparent panel interior
    """
    scene = reset_scene()
    scene.cycles.samples = 72
    setup_camera_and_lights(scene, ortho_scale=55.0, res_x=1024, res_y=1024)

    # Shadow catcher ONLY under the outer shadow zone (NOT inside 9..46 center void!)
    # Build shadow catcher as a square ring from radius 18.5 (=27.5-9.0) to 25.5 (=27.5-2.0)
    sc_bm = bmesh.new()
    o, i = 25.45, 18.52
    for pts in [
        [(-o, o), (-i, i), (i, i), (o, o)],
        [(-o, -o), (o, -o), (i, -i), (-i, -i)],
        [(-o, -o), (-i, -i), (-i, i), (-o, o)],
        [(o, -o), (o, o), (i, i), (i, -i)],
    ]:
        sc_bm.faces.new([sc_bm.verts.new((x, y, 0.0)) for (x, y) in pts])
    sc_obj = link_mesh(scene, "AtlasShadowCatcher", sc_bm, None)
    sc_obj.is_shadow_catcher = True

    mat_wood_h = make_espresso_walnut_material("Wood_H", rotate_90=False, scale=(0.045, 0.14, 1.0))
    mat_wood_v = make_espresso_walnut_material("Wood_V", rotate_90=True,  scale=(0.045, 0.14, 1.0))
    mat_black  = make_anodized_black_material("AnodBlack", brightness=1.15, roughness=0.34)
    mat_black_deep = make_anodized_black_material("AnodGroove", brightness=0.55, roughness=0.48)
    mat_brass  = make_antique_brass_material("BrassTrim", dark_factor=1.08)
    mat_bronze = make_dark_bronze_material("BronzeRecess")

    # Backing chassis uniting the frame cleanly (3.15 .. 9.0 -> r = 24.35 .. 18.50)
    make_mitered_ring(scene, "ChassisBase", 24.35, 18.50, 0.05, 0.65, mat_black_deep, mat_black_deep, bevel=0.06, segments=1)

    # Outer matte-black anodized chamfered lip (3.15 .. 3.92 -> r = 24.35 .. 23.58)
    make_mitered_ring(scene, "OuterAnodLip", 24.35, 23.58, 0.10, 1.35, mat_black, mat_black, bevel=0.22, segments=3)

    # Main quarter-sawn dark smoked espresso walnut plank (4.10 .. 7.42 -> r = 23.40 .. 20.08)
    make_mitered_ring(scene, "WalnutBeam", 23.40, 20.08, 0.25, 1.85, mat_wood_h, mat_wood_v, bevel=0.34, segments=3)

    # Stepped matte-black anodized inner bezel (7.60 .. 8.50 -> r = 19.90 .. 19.00)
    make_mitered_ring(scene, "InnerAnodStep", 19.90, 19.00, 0.15, 1.32, mat_black, mat_black, bevel=0.18, segments=2)

    # Machined brushed antique-brass inner hairline pinstripe (8.50 .. 9.00 -> r = 19.00 .. 18.50)
    make_mitered_ring(scene, "InnerBrassPin", 19.00, 18.50, 0.15, 1.48, mat_brass, mat_brass, bevel=0.12, segments=2)

    # Integrated compact cast-brass corner brackets built right into the atlas corners (2.95..12.8)
    # so small compact/tooltip/row panels ALSO look crisp even without the large overhanging overlays.
    for sx in (-1, 1):
        for sy in (-1, 1):
            tag = f"C_{'L' if sx < 0 else 'R'}{'T' if sy > 0 else 'B'}"
            # L-shaped chamfered corner cap seated along outer edge of walnut (r=24.48 -> r=19.85, span=9.6)
            # Coordinates in corner-local frame where (0,0) is outer corner (+24.45*sx, +24.45*sy)
            def to_world(lx, ly):
                return (sx * (24.45 - lx), sy * (24.45 - ly))

            # Main L-bracket body (covers outer corner nicely within 2..13 corner cap)
            l_pts_local = [
                (0.0, 0.0), (9.5, 0.0), (8.6, 1.6), (5.0, 1.6),
                (5.0, 5.0), (1.6, 5.0), (1.6, 8.6), (0.0, 9.5)
            ]
            # Ensure CCW winding regardless of sign flip
            l_pts = [to_world(lx, ly) for (lx, ly) in l_pts_local]
            if sx * sy > 0:
                l_pts.reverse()
            make_extruded_poly(scene, f"{tag}_Bracket", l_pts, 1.25, 2.25, mat_brass, bevel=0.18, segments=2)

            # Dark bronze recessed square well in corner elbow
            cx, cy = to_world(2.6, 2.6)
            make_beveled_box(scene, f"{tag}_Well", cx - 1.55, cy - 1.55, cx + 1.55, cy + 1.55, 2.05, 2.38, mat_bronze, bevel=0.10, segments=2)

            # 4-facet pyramidal corner diamond boss
            make_pyramid_boss(scene, f"{tag}_Diamond", cx, cy, 2.30, 3.05, 1.22, mat_brass, bevel=0.07)

            # Twin micro-rivets along the two L arms
            rx1, ry1 = to_world(7.2, 0.82)
            rx2, ry2 = to_world(0.82, 7.2)
            make_rivet(scene, f"{tag}_Riv1", rx1, ry1, 2.22, 0.34, 0.22, mat_brass)
            make_rivet(scene, f"{tag}_Riv2", rx2, ry2, 2.22, 0.34, 0.22, mat_brass)

    out_png = os.path.join(RENDER_TMP, "atlas.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    return out_png


# ---------------------------------------------------------------------------
# Asset 2: Overhanging Sculpted Cast Antique-Brass Corner L-Clasp Hardware
# ---------------------------------------------------------------------------

def render_corner_hardware():
    """
    Renders 4 individually top-left-lit 256x256 sculpted cast-brass L-clasp corner
    overlays (TL, TR, BL, BR) modeled directly from Kit Sheet #1:
    - Stepped beveled L-bracket with scalloped tapered wings
    - Raised beveled square collar + 4-facet pyramidal diamond corner boss
    - Recessed dark-bronze engraved geometric chevron inlays along both arms
    - 3 hemispherical micro-rivets (inner elbow + both wing tips)
    - Real Cycles shadow catcher drop shadow beneath the hardware!
    """
    out_paths = {}
    configs = [
        ("tl",  1,  1),
        ("tr", -1,  1),
        ("bl",  1, -1),
        ("br", -1, -1),
    ]
    for code, sx, sy in configs:
        scene = reset_scene()
        scene.cycles.samples = 64
        # 20x20 unit ortho canvas; corner sits near outer-corner quadrant so shadow has room
        setup_camera_and_lights(scene, ortho_scale=20.0, res_x=256, res_y=256)
        add_shadow_catcher(scene, 20.0, 20.0, z=0.0)

        mat_brass  = make_antique_brass_material("BrassClasp", dark_factor=1.12)
        mat_brass_hi = make_antique_brass_material("BrassDiamond", dark_factor=1.22)
        mat_bronze = make_dark_bronze_material("BronzeFiligree")
        mat_black  = make_anodized_black_material("ClaspUnder", brightness=0.8, roughness=0.4)

        # Helper mapping canonical TL local coords (u in [0..16], v in [0..16] from corner tip)
        # where u=0, v=0 sits at (-8.2, +8.2) for TL (leaving 1.8 units margin for outer shadow/overhang)
        def pt(u, v):
            return (sx * (-8.2 + u), sy * (8.2 - v))

        def poly(name, local_pts, z0, z1, mat, bevel=0.14, seg=2):
            pts = [pt(u, v) for (u, v) in local_pts]
            if sx * sy < 0:
                pts.reverse()
            return make_extruded_poly(scene, name, pts, z0, z1, mat, bevel=bevel, seg=seg) if False else \
                   make_extruded_poly(scene, name, pts, z0, z1, mat, bevel=bevel, segments=seg)

        # Under-plate dark anodized shadow riser (gives chunky cast-metal profile)
        base_shape = [
            (0.0, 0.0), (15.6, 0.0), (14.6, 1.5), (12.8, 3.8), (7.6, 3.8),
            (7.6, 7.6), (3.8, 7.6), (3.8, 12.8), (1.5, 14.6), (0.0, 15.6)
        ]
        poly("UnderPlate", base_shape, 0.06, 0.48, mat_black, bevel=0.10, seg=2)

        # Main cast antique-brass stepped L-bracket (Kit Sheet #1 silhouette!)
        brass_shape = [
            (0.15, 0.15), (15.35, 0.15), (14.35, 1.55), (12.55, 3.65), (7.45, 3.65),
            (7.45, 7.45), (3.65, 7.45), (3.65, 12.55), (1.55, 14.35), (0.15, 15.35)
        ]
        poly("MainClasp", brass_shape, 0.35, 1.35, mat_brass, bevel=0.22, seg=3)

        # Recessed oxidized dark-bronze filigree channel panels along horizontal & vertical arms
        h_inlay = [(7.4, 1.05), (13.3, 1.05), (11.9, 2.75), (7.4, 2.75)]
        v_inlay = [(1.05, 7.4), (2.75, 7.4), (2.75, 11.9), (1.05, 13.3)]
        poly("H_Inlay", h_inlay, 1.18, 1.40, mat_bronze, bevel=0.06, seg=1)
        poly("V_Inlay", v_inlay, 1.18, 1.40, mat_bronze, bevel=0.06, seg=1)

        # Raised geometric chevron bars inlaid inside both recessed filigree channels (Warcraft + ProArt!)
        h_chev1 = [(8.1, 1.35), (10.0, 1.35), (9.05, 2.45)]
        h_chev2 = [(10.3, 2.45), (11.2, 1.35), (12.1, 2.45)]
        v_chev1 = [(1.35, 8.1), (2.45, 9.05), (1.35, 10.0)]
        v_chev2 = [(2.45, 10.3), (1.35, 11.2), (2.45, 12.1)]
        poly("H_Chev1", h_chev1, 1.32, 1.58, mat_brass, bevel=0.05, seg=2)
        poly("H_Chev2", h_chev2, 1.32, 1.58, mat_brass, bevel=0.05, seg=2)
        poly("V_Chev1", v_chev1, 1.32, 1.58, mat_brass, bevel=0.05, seg=2)
        poly("V_Chev2", v_chev2, 1.32, 1.58, mat_brass, bevel=0.05, seg=2)

        # Raised chamfered corner collar housing the diamond boss
        collar = [(0.9, 0.9), (6.8, 0.9), (6.8, 6.8), (0.9, 6.8)]
        poly("CornerCollar", collar, 1.15, 1.62, mat_brass, bevel=0.16, seg=2)
        well = [(1.55, 1.55), (6.15, 1.55), (6.15, 6.15), (1.55, 6.15)]
        poly("CornerWell", well, 1.42, 1.68, mat_bronze, bevel=0.08, seg=1)

        # 4-facet pyramidal diamond boss rotated 45 degrees (classic diamond stud!)
        dx, dy = pt(3.85, 3.85)
        bm = bmesh.new()
        r_d = 2.05
        v_e = bm.verts.new((dx + r_d, dy, 1.60))
        v_n = bm.verts.new((dx, dy + r_d, 1.60))
        v_w = bm.verts.new((dx - r_d, dy, 1.60))
        v_s = bm.verts.new((dx, dy - r_d, 1.60))
        v_p = bm.verts.new((dx, dy, 2.75))
        bm.faces.new((v_e, v_n, v_p))
        bm.faces.new((v_n, v_w, v_p))
        bm.faces.new((v_w, v_s, v_p))
        bm.faces.new((v_s, v_e, v_p))
        bm.faces.new((v_s, v_w, v_n, v_e))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.08, segments=2, affect="EDGES", clamp_overlap=True)
        link_mesh(scene, "CornerDiamond", bm, mat_brass_hi, smooth=False)

        # 3 raised hemispherical brass micro-rivets (inner elbow + both tapered wing tips)
        for idx, (ru, rv) in enumerate([(6.35, 6.35), (13.85, 1.05), (1.05, 13.85)]):
            rx, ry = pt(ru, rv)
            make_rivet(scene, f"Riv_{idx}", rx, ry, 1.32, 0.42, 0.28, mat_brass_hi)

        out_png = os.path.join(RENDER_TMP, f"corner_{code}.png")
        scene.render.filepath = out_png
        bpy.ops.render.render(write_still=True)
        out_paths[code] = out_png
    return out_paths


# ---------------------------------------------------------------------------
# Asset 3: 3D Studio-Lit Smoked Obsidian-Espresso Satin Panel Surface (512x512)
# ---------------------------------------------------------------------------

def render_panel_surface():
    scene = reset_scene()
    scene.cycles.samples = 48
    setup_camera_and_lights(scene, ortho_scale=20.0, res_x=512, res_y=512)

    mat_panel = make_anodized_black_material("Mat_PanelSatin", brightness=1.55, roughness=0.42)
    # Warm espresso tint mixed softly into the satin obsidian plate
    nt = mat_panel.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    # Subtle warm dark espresso-obsidian base
    for link in list(bsdf.inputs["Base Color"].links):
        nt.links.remove(link)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (0.04, 0.35, 1.0)
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = load_image("black_walnut_veneer_01/Diffuse.jpg", "sRGB")
    nt.links.new(mp.outputs["Vector"], tex.inputs["Vector"])

    # Mix subtle micro-grain (12%) over sleek dark espresso-obsidian
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MIX"
    mix.inputs["Factor"].default_value = 0.14
    mix.inputs["A"].default_value = (0.024, 0.019, 0.016, 1.0)
    # Darken wood map heavily before subtle mix
    mul = nt.nodes.new("ShaderNodeMix")
    mul.data_type = "RGBA"
    mul.blend_type = "MULTIPLY"
    mul.inputs["Factor"].default_value = 1.0
    mul.inputs["B"].default_value = (0.065, 0.042, 0.026, 1.0)
    nt.links.new(tex.outputs["Color"], mul.inputs["A"])
    nt.links.new(mul.outputs["Result"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])

    # Flat satin slab + raised recessed framing lip around perimeter (just outside view) to cast natural soft inner AO vignette!
    make_beveled_box(scene, "PanelSlab", -10.5, -10.5, 10.5, 10.5, 0.0, 0.4, mat_panel, bevel=0.0, segments=1)
    mat_wall = make_anodized_black_material("VignetteWall", brightness=0.3, roughness=0.9)
    make_mitered_ring(scene, "VignetteFrame", 12.0, 9.95, 0.4, 2.2, mat_wall, mat_wall, bevel=0.05, segments=1)

    out_png = os.path.join(RENDER_TMP, "panel.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    return out_png


# ---------------------------------------------------------------------------
# Asset 4: 3D Diamond-Chamfered Title Plaque (512x128 -> sliced L/M/R)
# ---------------------------------------------------------------------------

def render_title_plaque():
    """
    Modeled directly from Kit Sheet #2 ("KNOWLEDGE"):
    - Wide 512x128 orthographic bar (world 40 x 10 units)
    - Left & right pointed hexagonal/diamond beveled antique-brass endcaps with dark rivets
    - Crisp beveled machined antique-brass top/bottom frame rim
    - Deep matte-black anodized recessed nameplate face
    - Soft Cycles shadow-catcher drop shadow
    """
    scene = reset_scene()
    scene.cycles.samples = 64
    setup_camera_and_lights(scene, ortho_scale=40.0, res_x=512, res_y=128)
    add_shadow_catcher(scene, 40.0, 10.0, z=0.0)

    mat_brass  = make_antique_brass_material("PlaqueBrass", dark_factor=1.14)
    mat_bronze = make_dark_bronze_material("PlaqueBronze")
    mat_face   = make_anodized_black_material("PlaqueFace", brightness=0.85, roughness=0.38)

    # Outer pointed hexagonal antique-brass bezel (x in [-18.6, 18.6], y in [-3.8, 3.8])
    outer_hex = [
        (-18.6, 0.0), (-15.0, -3.75), (15.0, -3.75),
        (18.6, 0.0),  (15.0, 3.75),   (-15.0, 3.75),
    ]
    make_extruded_poly(scene, "PlaqueOuterBrass", outer_hex, 0.12, 1.35, mat_brass, bevel=0.22, segments=3)

    # Recessed dark-bronze inner step
    step_hex = [
        (-17.1, 0.0), (-14.2, -2.95), (14.2, -2.95),
        (17.1, 0.0),  (14.2, 2.95),   (-14.2, 2.95),
    ]
    make_extruded_poly(scene, "PlaqueBronzeStep", step_hex, 1.15, 1.45, mat_bronze, bevel=0.10, segments=2)

    # Sleek matte-black anodized satin face recessed inside the brass rim
    inner_hex = [
        (-16.1, 0.0), (-13.6, -2.55), (13.6, -2.55),
        (16.1, 0.0),  (13.6, 2.55),   (-13.6, 2.55),
    ]
    make_extruded_poly(scene, "PlaqueFace", inner_hex, 1.25, 1.56, mat_face, bevel=0.10, segments=2)

    # Subtle antique-brass corner rivets on left & right pointed shoulders
    make_rivet(scene, "PlaqueRivL", -14.75, 0.0, 1.55, 0.36, 0.24, mat_brass)
    make_rivet(scene, "PlaqueRivR",  14.75, 0.0, 1.55, 0.36, 0.24, mat_brass)

    out_png = os.path.join(RENDER_TMP, "plaque_full.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    return out_png


# ---------------------------------------------------------------------------
# Asset 5, 6, 7: 3D Action Button Socket Well, Single-Tex Slot Bezel & Brass Icon Rim
# ---------------------------------------------------------------------------

def render_action_button_kit():
    paths = {}

    # 5A: Recessed Matte-Black Anodized Empty Slot Well (256x256, Kit Sheet #4a)
    scene = reset_scene()
    scene.cycles.samples = 56
    setup_camera_and_lights(scene, ortho_scale=20.0, res_x=256, res_y=256)
    mat_well_bg = make_anodized_black_material("SlotWellFloor", brightness=0.58, roughness=0.45)
    mat_well_rim = make_anodized_black_material("SlotWellRim", brightness=1.18, roughness=0.32)
    mat_bronze = make_dark_bronze_material("SlotNotch")

    # Recessed dark satin floor
    make_beveled_box(scene, "WellFloor", -10.2, -10.2, 10.2, 10.2, 0.0, 0.3, mat_well_bg, bevel=0.0, segments=1)
    # Beveled inner socket walls casting subtle shadow inward
    make_mitered_ring(scene, "WellWall", 10.4, 8.65, 0.2, 1.55, mat_well_rim, mat_well_rim, bevel=0.22, segments=2)
    # Subtle CNC corner notch tabs (Kit Sheet #4a precision socket look!)
    for sx in (-1, 1):
        for sy in (-1, 1):
            pts = [(sx * 8.7, sy * 8.7), (sx * 6.8, sy * 8.7), (sx * 8.7, sy * 6.8)]
            if sx * sy < 0:
                pts.reverse()
            make_extruded_poly(scene, f"Notch_{sx}_{sy}", pts, 0.25, 0.65, mat_well_rim, bevel=0.06, segments=1)

    p_well = os.path.join(RENDER_TMP, "slot_well.png")
    scene.render.filepath = p_well
    bpy.ops.render.render(write_still=True)
    paths["well"] = p_well

    # 5B: Single-Texture 3D Sculpted Action Slot Bezel (256x256 on exact 55x55 grid!)
    # Outer edge 2.4..9.4, inner center 9.4..45.6 strictly transparent so well & spell icon show cleanly!
    scene = reset_scene()
    scene.cycles.samples = 64
    setup_camera_and_lights(scene, ortho_scale=55.0, res_x=256, res_y=256)

    mat_wood_h = make_espresso_walnut_material("SlotWoodH", rotate_90=False, scale=(0.06, 0.16, 1.0))
    mat_wood_v = make_espresso_walnut_material("SlotWoodV", rotate_90=True,  scale=(0.06, 0.16, 1.0))
    mat_black  = make_anodized_black_material("SlotBlack", brightness=1.18, roughness=0.32)
    mat_brass  = make_antique_brass_material("SlotBrass", dark_factor=1.10)

    # Outer beveled matte-black lip (3.0..4.2 -> r=24.5..23.3)
    make_mitered_ring(scene, "SlotOuterBlack", 24.5, 23.3, 0.1, 1.25, mat_black, mat_black, bevel=0.22, segments=2)
    # Dark smoked walnut collar (4.2..7.6 -> r=23.3..19.9)
    make_mitered_ring(scene, "SlotWalnut", 23.3, 19.9, 0.2, 1.65, mat_wood_h, mat_wood_v, bevel=0.30, segments=2)
    # Inner chamfered matte-black bezel (7.6..8.7 -> r=19.9..18.8)
    make_mitered_ring(scene, "SlotInnerBlack", 19.9, 18.8, 0.2, 1.32, mat_black, mat_black, bevel=0.16, segments=2)
    # Fine brushed antique-brass inner collar (8.7..9.4 -> r=18.8..18.1)
    make_mitered_ring(scene, "SlotInnerBrass", 18.8, 18.1, 0.2, 1.48, mat_brass, mat_brass, bevel=0.12, segments=2)

    # Crisp 3D cast-brass micro corner brackets at all 4 corners
    for sx in (-1, 1):
        for sy in (-1, 1):
            def wpt(u, v):
                return (sx * (24.55 - u), sy * (24.55 - v))
            pts = [wpt(0, 0), wpt(8.2, 0), wpt(7.2, 1.8), wpt(3.8, 1.8),
                   wpt(3.8, 3.8), wpt(1.8, 3.8), wpt(1.8, 7.2), wpt(0, 8.2)]
            if sx * sy > 0:
                pts.reverse()
            make_extruded_poly(scene, f"SlotC_{sx}_{sy}", pts, 1.2, 2.05, mat_brass, bevel=0.18, segments=2)
            dx, dy = wpt(2.0, 2.0)
            make_pyramid_boss(scene, f"SlotD_{sx}_{sy}", dx, dy, 2.0, 2.65, 0.95, mat_brass, bevel=0.06)

    p_bezel = os.path.join(RENDER_TMP, "slot_bezel.png")
    scene.render.filepath = p_bezel
    bpy.ops.render.render(write_still=True)
    paths["bezel"] = p_bezel

    # 5C: Machined Brushed Antique-Brass Inner Spell Icon Rim (256x256, replaces UI-Quickslot2!)
    scene = reset_scene()
    scene.cycles.samples = 64
    setup_camera_and_lights(scene, ortho_scale=20.0, res_x=256, res_y=256)
    mat_brass = make_antique_brass_material("IconRimBrass", dark_factor=1.18)
    mat_dark  = make_anodized_black_material("IconRimDark", brightness=0.7, roughness=0.35)

    # Sleek thin machined outer dark lip + gleaming brushed-brass chamfer hugging the spell icon
    make_mitered_ring(scene, "IconOuterDark", 9.95, 9.35, 0.1, 0.65, mat_dark, mat_dark, bevel=0.08, segments=2)
    make_mitered_ring(scene, "IconBrassRim", 9.45, 8.62, 0.2, 0.92, mat_brass, mat_brass, bevel=0.14, segments=3)
    # Subtle micro corner reinforcement bevels
    for sx in (-1, 1):
        for sy in (-1, 1):
            pts = [
                (sx * 9.5, sy * 9.5), (sx * 7.2, sy * 9.5), (sx * 7.5, sy * 8.45),
                (sx * 8.45, sy * 8.45), (sx * 8.45, sy * 7.5), (sx * 9.5, sy * 7.2)
            ]
            if sx * sy < 0:
                pts.reverse()
            make_extruded_poly(scene, f"IconC_{sx}_{sy}", pts, 0.55, 1.08, mat_brass, bevel=0.08, segments=2)

    p_icon = os.path.join(RENDER_TMP, "icon_rim.png")
    scene.render.filepath = p_icon
    bpy.ops.render.render(write_still=True)
    paths["icon_rim"] = p_icon

    return paths


# ---------------------------------------------------------------------------
# Asset 8: 3D Cast-Brass Vertical Action Bar Cradle End-Cap Brackets (128x256)
# ---------------------------------------------------------------------------

def render_cradle_endcaps():
    paths = {}
    for side, sx in (("l", -1), ("r", 1)):
        scene = reset_scene()
        scene.cycles.samples = 64
        setup_camera_and_lights(scene, ortho_scale=20.0, res_x=128, res_y=256)
        add_shadow_catcher(scene, 10.0, 20.0, z=0.0)

        mat_brass  = make_antique_brass_material("CradleBrass", dark_factor=1.14)
        mat_bronze = make_dark_bronze_material("CradleBronze")
        mat_black  = make_anodized_black_material("CradleBlack", brightness=0.8, roughness=0.35)

        # Canonical right endcap shape (x in [-3.5..+3.8], y in [-9.2..+9.2]), mirrored for left
        def pt(x, y):
            return (sx * x, y)

        def poly(name, lpts, z0, z1, mat, bevel=0.16, seg=2):
            pts = [pt(x, y) for (x, y) in lpts]
            if sx < 0:
                pts.reverse()
            return make_extruded_poly(scene, name, pts, z0, z1, mat, bevel=bevel, segments=seg)

        # Outer dark riser
        outer = [(-2.6, -9.0), (2.2, -9.0), (3.8, -7.2), (3.8, 7.2), (2.2, 9.0), (-2.6, 9.0),
                 (-2.6, 6.2), (-0.6, 5.4), (-0.6, -5.4), (-2.6, -6.2)]
        poly("EndOuter", outer, 0.06, 0.45, mat_black, bevel=0.10, seg=2)

        # Cast antique-brass main clamp bracket (Kit Sheet #4 right-hand endcap!)
        body = [(-2.4, -8.8), (2.0, -8.8), (3.55, -7.0), (3.55, 7.0), (2.0, 8.8), (-2.4, 8.8),
                (-2.4, 6.35), (-0.45, 5.55), (-0.45, -5.55), (-2.4, -6.35)]
        poly("EndBrass", body, 0.35, 1.35, mat_brass, bevel=0.22, seg=3)

        # Vertical recessed bronze decorative channel along the spine
        spine = [(0.6, -5.8), (2.3, -5.2), (2.3, 5.2), (0.6, 5.8)]
        poly("EndSpine", spine, 1.15, 1.42, mat_bronze, bevel=0.08, seg=2)

        # Raised central ridge bar inside spine
        ridge = [(1.15, -4.4), (1.75, -4.0), (1.75, 4.0), (1.15, 4.4)]
        poly("EndRidge", ridge, 1.35, 1.65, mat_brass, bevel=0.06, seg=2)

        # Twin top & bottom hemispherical cast-brass rivets
        for ry in (-7.45, 7.45):
            rx, _ = pt(0.75, ry)
            make_rivet(scene, f"EndRiv_{ry}", rx, ry, 1.32, 0.48, 0.30, mat_brass)

        out_png = os.path.join(RENDER_TMP, f"cradle_end_{side}.png")
        scene.render.filepath = out_png
        bpy.ops.render.render(write_still=True)
        paths[side] = out_png
    return paths


# ---------------------------------------------------------------------------
# Asset 9: 3D Satin-Metallic Beveled Status Bar Texture (512x64 -> bar-espresso)
# ---------------------------------------------------------------------------

def render_satin_bar():
    """
    Neutral white/silver satin-metallic beveled bar (512x64) so WoW's SetStatusBarColor
    keeps exact class/health/energy/mana/focus/cast colors while adding silky 3D depth!
    """
    scene = reset_scene()
    scene.cycles.samples = 48
    setup_camera_and_lights(scene, ortho_scale=32.0, res_x=512, res_y=64)

    mat_bar = make_satin_bar_material("SatinBar")
    # Gently domed horizontal bar slab spanning full 32x4 viewport
    bm = bmesh.new()
    segs_y = 24
    for iy in range(segs_y + 1):
        t = iy / segs_y  # 0..1 bottom to top
        y = -2.1 + t * 4.2
        # Subtle curved cylinder crown + crisp top/bottom bevel lip
        yn = (t - 0.5) * 2.0  # -1..1
        z = 0.65 * math.sqrt(max(0.0, 1.0 - (yn * 0.78) ** 2))
        bm.verts.new((-17.0, y, z))
        bm.verts.new((17.0, y, z))
    bm.verts.ensure_lookup_table()
    for iy in range(segs_y):
        v0 = bm.verts[iy * 2]
        v1 = bm.verts[iy * 2 + 1]
        v2 = bm.verts[(iy + 1) * 2 + 1]
        v3 = bm.verts[(iy + 1) * 2]
        bm.faces.new((v0, v1, v2, v3))
    link_mesh(scene, "StatusBarCurve", bm, mat_bar, smooth=True)

    out_png = os.path.join(RENDER_TMP, "bar_espresso.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    return out_png


# ---------------------------------------------------------------------------
# Asset 10 & 11: 3D Map Circular Brass Ring (128x128) + Chamfered Crumb Pill (256x64)
# ---------------------------------------------------------------------------

def render_map_chrome():
    paths = {}

    # 10: 3D Cast Antique-Brass Circular Ring Bezel for Waybound_Map X.LEISTE toggle buttons
    scene = reset_scene()
    scene.cycles.samples = 64
    setup_camera_and_lights(scene, ortho_scale=20.0, res_x=128, res_y=128)
    add_shadow_catcher(scene, 20.0, 20.0, z=0.0)

    mat_brass = make_antique_brass_material("MapRingBrass", dark_factor=1.15)
    mat_dark  = make_anodized_black_material("MapRingDark", brightness=0.75, roughness=0.35)

    # Outer dark chamfer ring + raised beveled antique-brass torus ring
    def make_annulus(name, r_out, r_in, z0, z1, mat, segs=64, bev=0.14):
        bm = bmesh.new()
        out_b, in_b = [], []
        for k in range(segs):
            a = 2.0 * math.pi * k / segs
            ca, sa = math.cos(a), math.sin(a)
            out_b.append(bm.verts.new((r_out * ca, r_out * sa, z0)))
            in_b.append(bm.verts.new((r_in * ca, r_in * sa, z0)))
        faces = []
        for k in range(segs):
            kn = (k + 1) % segs
            faces.append(bm.faces.new((out_b[k], out_b[kn], in_b[kn], in_b[k])))
        ret = bmesh.ops.extrude_face_region(bm, geom=faces)
        for e in ret["geom"]:
            if isinstance(e, bmesh.types.BMVert):
                e.co.z = z1
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bev, segments=2, affect="EDGES", clamp_overlap=True)
        return link_mesh(scene, name, bm, mat, smooth=True)

    make_annulus("RingDarkOuter", 9.0, 7.6, 0.08, 0.72, mat_dark, bev=0.12)
    make_annulus("RingBrass",     8.65, 7.55, 0.35, 1.15, mat_brass, bev=0.16)

    p_ring = os.path.join(RENDER_TMP, "map_ring.png")
    scene.render.filepath = p_ring
    bpy.ops.render.render(write_still=True)
    paths["map_ring"] = p_ring

    # 11: 3D Chamfered Matte-Obsidian Breadcrumb Pill with Brushed Brass Bottom Accent (256x64)
    scene = reset_scene()
    scene.cycles.samples = 56
    setup_camera_and_lights(scene, ortho_scale=32.0, res_x=256, res_y=64)
    add_shadow_catcher(scene, 32.0, 8.0, z=0.0)

    mat_pill  = make_anodized_black_material("CrumbPill", brightness=1.15, roughness=0.38)
    mat_brass = make_antique_brass_material("CrumbBrass", dark_factor=1.12)

    # Subtle chamfered rectangle capsule
    c = 1.1
    W, H = 15.1, 3.25
    pts = [
        (-W + c, -H), (W - c, -H), (W, -H + c), (W, H - c),
        (W - c, H), (-W + c, H), (-W, H - c), (-W, -H + c)
    ]
    make_extruded_poly(scene, "CrumbBody", pts, 0.15, 0.92, mat_pill, bevel=0.18, segments=2)
    # Brushed antique-brass hairline bottom accent bar (Kit Sheet #6!)
    make_beveled_box(scene, "CrumbBrassLine", -W + c + 0.3, -H - 0.05, W - c - 0.3, -H + 0.34, 0.18, 1.05, mat_brass, bevel=0.06, segments=2)
    # Whisper-thin top dark brass lip
    make_beveled_box(scene, "CrumbTopLip", -W + c + 0.3, H - 0.24, W - c - 0.3, H + 0.04, 0.18, 0.98, mat_brass, bevel=0.05, segments=2)

    p_crumb = os.path.join(RENDER_TMP, "map_crumb.png")
    scene.render.filepath = p_crumb
    bpy.ops.render.render(write_still=True)
    paths["map_crumb"] = p_crumb

    return paths


# ---------------------------------------------------------------------------
# Main Runner
# ---------------------------------------------------------------------------

def main():
    print("[EspressoStudio] 1/7 Rendering Master 55x55 9-slice atlas (1024x1024)...")
    render_master_atlas()
    print("[EspressoStudio] 2/7 Rendering 4 overhanging cast-brass corner clasps (256x256 x4)...")
    render_corner_hardware()
    print("[EspressoStudio] 3/7 Rendering smoked espresso-obsidian panel fill (512x512)...")
    render_panel_surface()
    print("[EspressoStudio] 4/7 Rendering diamond-chamfered title plaque (512x128)...")
    render_title_plaque()
    print("[EspressoStudio] 5/7 Rendering action button socket kit (well, bezel, icon rim)...")
    render_action_button_kit()
    print("[EspressoStudio] 6/7 Rendering vertical cast-brass cradle endcaps (128x256 x2)...")
    render_cradle_endcaps()
    print("[EspressoStudio] 7/7 Rendering satin status bar + map chrome (ring, crumb)...")
    render_satin_bar()
    render_map_chrome()
    print("[EspressoStudio] ALL BLENDER 3D RENDERS COMPLETE ->", RENDER_TMP)


if __name__ == "__main__":
    main()
