#!/usr/bin/env python3
"""
SquanchOn Espresso & Brass Studio v2 — Blender 5.3 Cycles PBR 3D UI Asset Pipeline.

Calibrated directly to the approved 3D Material & Component Kit Sheet RGB palette
(HDR-safe velvety satin antique brass with ZERO chrome-white blow-out, rich visible
quarter-sawn smoky espresso walnut [85,61,47], crisp matte-black anodized aluminum
[34,34,35], and deep matte charcoal empty button sockets [27,28,29]).

Usage:
    blender -b --factory-startup --python build_blender_assets.py
"""

import math
import os
import bpy
import bmesh

PBR_DIR = "/home/wissenschafter/.cache/espresso-studio-pbr"
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ADDON_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
OUT_BORDERS = os.path.join(ADDON_DIR, "media", "borders")
OUT_TEXTURES = os.path.join(ADDON_DIR, "media", "textures")
RENDER_TMP = "/home/wissenschafter/.gemini/antigravity-cli/brain/d15ef08c-d501-4dec-97b1-002bae329535/scratch/blender-renders-v2"

os.makedirs(OUT_BORDERS, exist_ok=True)
os.makedirs(OUT_TEXTURES, exist_ok=True)
os.makedirs(RENDER_TMP, exist_ok=True)


# ---------------------------------------------------------------------------
# Scene, HDR-Safe Studio World & 3-Point Lighting Rig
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
    # Calibrated sRGB exposure so highlights never blow out to harsh chrome-white on HDR displays
    scene.view_settings.exposure = -0.15
    scene.view_settings.gamma = 1.0
    setup_world(scene)
    return scene


def setup_world(scene):
    """Soft satin studio dome (no blown-out white specular spikes on metallic brass)."""
    world = bpy.data.worlds.new("EspressoStudioWorldV2")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg_cam = nt.nodes.new("ShaderNodeBackground")
    bg_cam.inputs["Color"].default_value = (0.0, 0.0, 0.0, 1.0)
    bg_cam.inputs["Strength"].default_value = 0.0

    bg_env = nt.nodes.new("ShaderNodeBackground")
    bg_env.inputs["Strength"].default_value = 0.92

    lp = nt.nodes.new("ShaderNodeLightPath")
    mix = nt.nodes.new("ShaderNodeMixShader")

    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Generated"], sep.inputs["Vector"])

    mul_x = nt.nodes.new("ShaderNodeMath"); mul_x.operation = "MULTIPLY"; mul_x.inputs[1].default_value = -0.28
    mul_y = nt.nodes.new("ShaderNodeMath"); mul_y.operation = "MULTIPLY"; mul_y.inputs[1].default_value = 0.36
    comb = nt.nodes.new("ShaderNodeMath"); comb.operation = "ADD"
    add_z = nt.nodes.new("ShaderNodeMath"); add_z.operation = "ADD"
    nt.links.new(sep.outputs["X"], mul_x.inputs[0])
    nt.links.new(sep.outputs["Y"], mul_y.inputs[0])
    nt.links.new(mul_x.outputs["Value"], comb.inputs[0])
    nt.links.new(mul_y.outputs["Value"], comb.inputs[1])
    nt.links.new(comb.outputs["Value"], add_z.inputs[0])
    nt.links.new(sep.outputs["Z"], add_z.inputs[1])

    ramp = nt.nodes.new("ShaderNodeValToRGB")
    cr = ramp.color_ramp
    cr.interpolation = "B_SPLINE"
    cr.elements[0].position = 0.06
    cr.elements[0].color = (0.05, 0.048, 0.045, 1.0)
    cr.elements[1].position = 0.38
    cr.elements[1].color = (0.28, 0.25, 0.21, 1.0)
    e2 = cr.elements.new(0.62)
    e2.color = (0.68, 0.62, 0.52, 1.0)
    e3 = cr.elements.new(0.84)
    e3.color = (0.34, 0.31, 0.27, 1.0)
    e4 = cr.elements.new(0.96)
    e4.color = (0.58, 0.54, 0.46, 1.0)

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

    # Soft broad studio key light (silky satin sheen, zero harsh clipped hotspots!)
    add_area("KeyLight", (-20.0, 26.0, 38.0), (34.0, -24.0, 0.0), 2650.0, 38.0, 32.0, (1.00, 0.96, 0.90))
    # Gentle upper-right rim fill for opposite bevel clarity
    add_area("RimLight", (28.0, 14.0, 22.0), (20.0, 44.0, 0.0), 1150.0, 32.0, 24.0, (0.98, 0.90, 0.78))
    # Even top diffused fill so wood grain reads clearly across all 4 beams
    add_area("TopFill", (0.0, 2.0, 44.0), (4.0, 0.0, 0.0), 1050.0, 62.0, 62.0, (0.96, 0.95, 0.93))
    # Subtle lower bounce
    add_area("BottomBounce", (2.0, -28.0, 18.0), (-48.0, 6.0, 0.0), 480.0, 42.0, 18.0, (0.94, 0.88, 0.78))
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
    return obj


# ---------------------------------------------------------------------------
# Kit-Sheet Calibrated PBR Material Library
# ---------------------------------------------------------------------------

def load_image(rel_path, colorspace="sRGB"):
    path = os.path.join(PBR_DIR, rel_path)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def make_espresso_walnut_material(name="Mat_EspressoWalnutV3", rotate_90=False, scale=(0.022, 0.068, 1.0)):
    """
    Bold, unmistakable quarter-sawn dark smoked espresso walnut calibrated so
    individual ebony pores and warm toasted-walnut grain streaks read clearly
    even when downscaled to 14-18px HUD frame beams on 1440p!
    """
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Specular IOR Level"].default_value = 0.44
    bsdf.inputs["Coat Weight"].default_value = 0.14
    bsdf.inputs["Coat Roughness"].default_value = 0.30

    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = scale
    if rotate_90:
        mp.inputs["Rotation"].default_value = (0.0, 0.0, math.radians(90.0))
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])

    # 1. Real CC0 scanned black walnut veneer (scaled boldly so fibers don't blur out at 14px!)
    tex_diff = nt.nodes.new("ShaderNodeTexImage")
    tex_diff.image = load_image("black_walnut_veneer_01/Diffuse.jpg", "sRGB")
    nt.links.new(mp.outputs["Vector"], tex_diff.inputs["Vector"])

    bc = nt.nodes.new("ShaderNodeBrightContrast")
    bc.inputs["Bright"].default_value = -0.02
    bc.inputs["Contrast"].default_value = 0.46
    nt.links.new(tex_diff.outputs["Color"], bc.inputs["Color"])

    # 2. Layered organic quarter-sawn macro wood-ring bands (gives unmistakable wood-plank figure!)
    mp_wave = nt.nodes.new("ShaderNodeMapping")
    mp_wave.inputs["Scale"].default_value = (0.09, 0.95, 1.0)
    if rotate_90:
        mp_wave.inputs["Rotation"].default_value = (0.0, 0.0, math.radians(90.0))
    nt.links.new(tc.outputs["Object"], mp_wave.inputs["Vector"])

    wave = nt.nodes.new("ShaderNodeTexWave")
    wave.wave_type = "BANDS"
    wave.bands_direction = "Y"
    wave.wave_profile = "SAW"
    wave.inputs["Scale"].default_value = 1.65
    wave.inputs["Distortion"].default_value = 4.2
    wave.inputs["Detail"].default_value = 6.0
    wave.inputs["Detail Scale"].default_value = 1.6
    wave.inputs["Detail Roughness"].default_value = 0.58
    nt.links.new(mp_wave.outputs["Vector"], wave.inputs["Vector"])

    # Rich ebony-to-toasted-walnut wood figure ramp (ZERO red/burgundy; authentic smoked walnut!)
    wramp = nt.nodes.new("ShaderNodeValToRGB")
    wcr = wramp.color_ramp
    wcr.interpolation = "B_SPLINE"
    wcr.elements[0].position = 0.14
    wcr.elements[0].color = (0.12, 0.072, 0.044, 1.0)  # Deep dark espresso pore vein
    wcr.elements[1].position = 0.52
    wcr.elements[1].color = (0.31, 0.195, 0.128, 1.0)  # Mid dark espresso walnut
    we2 = wcr.elements.new(0.86)
    we2.color = (0.48, 0.315, 0.212, 1.0)              # Warm toasted walnut heartwood highlight
    nt.links.new(wave.outputs["Fac"], wramp.inputs["Fac"])

    # Multiply scanned CC0 walnut veneer with bold macro wood veins
    wood_mul = nt.nodes.new("ShaderNodeMix")
    wood_mul.data_type = "RGBA"
    wood_mul.blend_type = "MULTIPLY"
    wood_mul.inputs["Factor"].default_value = 0.96
    nt.links.new(bc.outputs["Color"], wood_mul.inputs["A"])
    nt.links.new(wramp.outputs["Color"], wood_mul.inputs["B"])

    # Deep crevice AO so miter joints and anodized steps ground the wood plank
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 16
    ao.inputs["Distance"].default_value = 1.6
    nt.links.new(wood_mul.outputs["Result"], ao.inputs["Color"])

    ao_mix = nt.nodes.new("ShaderNodeMix")
    ao_mix.data_type = "RGBA"
    ao_mix.blend_type = "MULTIPLY"
    ao_mix.inputs["Factor"].default_value = 0.55
    nt.links.new(wood_mul.outputs["Result"], ao_mix.inputs["A"])
    nt.links.new(ao.outputs["AO"], ao_mix.inputs["B"])
    nt.links.new(ao_mix.outputs["Result"], bsdf.inputs["Base Color"])

    # Satin wood roughness modulated by grain pores (pores matte 0.68, smooth fibers satin 0.30)
    tex_rough = nt.nodes.new("ShaderNodeTexImage")
    tex_rough.image = load_image("black_walnut_veneer_01/Rough.png", "Non-Color")
    nt.links.new(mp.outputs["Vector"], tex_rough.inputs["Vector"])

    rmix = nt.nodes.new("ShaderNodeMix")
    rmix.data_type = "FLOAT"; rmix.inputs["Factor"].default_value = 0.40
    nt.links.new(tex_rough.outputs["Color"], rmix.inputs["A"])
    nt.links.new(wave.outputs["Fac"], rmix.inputs["B"])

    rmap = nt.nodes.new("ShaderNodeMapRange")
    rmap.inputs["To Min"].default_value = 0.30
    rmap.inputs["To Max"].default_value = 0.68
    nt.links.new(rmix.outputs["Result"], rmap.inputs["Value"])
    nt.links.new(rmap.outputs["Result"], bsdf.inputs["Roughness"])

    # Tactile dual-layer wood normal + carved pore bump so studio light catches wood ridges!
    tex_nor = nt.nodes.new("ShaderNodeTexImage")
    tex_nor.image = load_image("black_walnut_veneer_01/nor_gl.png", "Non-Color")
    nt.links.new(mp.outputs["Vector"], tex_nor.inputs["Vector"])
    nnode = nt.nodes.new("ShaderNodeNormalMap")
    nnode.inputs["Strength"].default_value = 1.25
    nt.links.new(tex_nor.outputs["Color"], nnode.inputs["Color"])

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.28
    bump.inputs["Distance"].default_value = 0.10
    nt.links.new(wave.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(nnode.outputs["Normal"], bump.inputs["Normal"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_anodized_black_material(name="Mat_AnodizedBlackV2", brightness=1.0, roughness=0.44):
    """
    Calibrated to Kit Sheet Matte Black Step: p10=[12,13,15], p50=[34,34,35], p90=[52,53,55].
    Crisp neutral architectural bead-blasted charcoal aluminum.
    """
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = 0.45
    bsdf.inputs["Specular IOR Level"].default_value = 0.48

    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (0.18, 0.18, 0.18)
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])

    tex_rough = nt.nodes.new("ShaderNodeTexImage")
    tex_rough.image = load_image("metal_plate_02/Rough.png", "Non-Color")
    nt.links.new(mp.outputs["Vector"], tex_rough.inputs["Vector"])

    rmap = nt.nodes.new("ShaderNodeMapRange")
    rmap.inputs["To Min"].default_value = max(0.28, roughness - 0.08)
    rmap.inputs["To Max"].default_value = min(0.68, roughness + 0.10)
    nt.links.new(tex_rough.outputs["Color"], rmap.inputs["Value"])
    nt.links.new(rmap.outputs["Result"], bsdf.inputs["Roughness"])

    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 22.0
    noise.inputs["Detail"].default_value = 8.0
    nt.links.new(tc.outputs["Object"], noise.inputs["Vector"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.04
    bump.inputs["Distance"].default_value = 0.06
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 16
    ao.inputs["Distance"].default_value = 1.6
    # Neutral matte charcoal linear RGB (~sRGB 34,34,36 under studio fill)
    base_col = (0.020 * brightness, 0.020 * brightness, 0.022 * brightness, 1.0)
    ao.inputs["Color"].default_value = base_col

    ao_mix = nt.nodes.new("ShaderNodeMix")
    ao_mix.data_type = "RGBA"
    ao_mix.blend_type = "MULTIPLY"
    ao_mix.inputs["Factor"].default_value = 0.65
    ao_mix.inputs["A"].default_value = base_col
    nt.links.new(ao.outputs["AO"], ao_mix.inputs["B"])
    nt.links.new(ao_mix.outputs["Result"], bsdf.inputs["Base Color"])

    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_antique_brass_material(name="Mat_AntiqueBrassV2", dark_factor=1.0, brush_axis="X"):
    """
    Calibrated to Kit Sheet Cast Brass L-Clasp & Cradle Endcap:
      p10=[53,39,22], p50=[125..139, 97..109, 62..71], p90=[165..190, 134..159, 92..113].
    Velvety hand-rubbed satin cast antique brass — ZERO harsh HDR chrome glare!
    """
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    # Satin cast bronze/brass: metallic 0.84 + higher roughness 0.34..0.50 = silky, never blinding white!
    bsdf.inputs["Metallic"].default_value = 0.84
    bsdf.inputs["Anisotropic"].default_value = 0.35
    bsdf.inputs["Coat Weight"].default_value = 0.0

    tc = nt.nodes.new("ShaderNodeTexCoord")

    mp_brush = nt.nodes.new("ShaderNodeMapping")
    mp_brush.inputs["Scale"].default_value = (0.35, 6.5, 1.0) if brush_axis == "X" else (6.5, 0.35, 1.0)
    nt.links.new(tc.outputs["Object"], mp_brush.inputs["Vector"])

    noise_brush = nt.nodes.new("ShaderNodeTexNoise")
    noise_brush.inputs["Scale"].default_value = 4.0
    noise_brush.inputs["Detail"].default_value = 9.0
    noise_brush.inputs["Roughness"].default_value = 0.62
    nt.links.new(mp_brush.outputs["Vector"], noise_brush.inputs["Vector"])

    mp_pat = nt.nodes.new("ShaderNodeMapping")
    mp_pat.inputs["Scale"].default_value = (0.14, 0.14, 0.14)
    nt.links.new(tc.outputs["Object"], mp_pat.inputs["Vector"])
    tex_pat = nt.nodes.new("ShaderNodeTexImage")
    tex_pat.image = load_image("metal_plate_02/Rough.png", "Non-Color")
    nt.links.new(mp_pat.outputs["Vector"], tex_pat.inputs["Vector"])

    rmix = nt.nodes.new("ShaderNodeMix")
    rmix.data_type = "FLOAT"
    rmix.inputs["Factor"].default_value = 0.42
    nt.links.new(noise_brush.outputs["Fac"], rmix.inputs["A"])
    nt.links.new(tex_pat.outputs["Color"], rmix.inputs["B"])

    rmap = nt.nodes.new("ShaderNodeMapRange")
    rmap.inputs["To Min"].default_value = 0.34
    rmap.inputs["To Max"].default_value = 0.52
    nt.links.new(rmix.outputs["Result"], rmap.inputs["Value"])
    nt.links.new(rmap.outputs["Result"], bsdf.inputs["Roughness"])

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.06
    bump.inputs["Distance"].default_value = 0.05
    nt.links.new(noise_brush.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 16
    ao.inputs["Distance"].default_value = 1.6

    # Warm muted antique champagne-brass (desaturated slightly vs yellow gold, matching Kit Sheet!)
    ao_ramp = nt.nodes.new("ShaderNodeValToRGB")
    cr = ao_ramp.color_ramp
    cr.elements[0].position = 0.22
    cr.elements[0].color = (0.068 * dark_factor, 0.044 * dark_factor, 0.018 * dark_factor, 1.0)
    cr.elements[1].position = 0.88
    cr.elements[1].color = (0.42 * dark_factor, 0.285 * dark_factor, 0.125 * dark_factor, 1.0)
    nt.links.new(ao.outputs["AO"], ao_ramp.inputs["Fac"])

    col_var = nt.nodes.new("ShaderNodeMix")
    col_var.data_type = "RGBA"
    col_var.blend_type = "MULTIPLY"
    col_var.inputs["Factor"].default_value = 0.14
    nt.links.new(ao_ramp.outputs["Color"], col_var.inputs["A"])
    nt.links.new(noise_brush.outputs["Color"], col_var.inputs["B"])
    nt.links.new(col_var.outputs["Result"], bsdf.inputs["Base Color"])

    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_dark_bronze_material(name="Mat_DarkBronzeV2"):
    return make_antique_brass_material(name=name, dark_factor=0.34)


# ---------------------------------------------------------------------------
# 3D Geometry Primitives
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
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=12, radius=radius)
    for v in bm.verts:
        if v.co.z < 0.0:
            v.co.z = 0.0
        else:
            v.co.z = v.co.z * (height / radius)
        v.co.x += x; v.co.y += y; v.co.z += z
    return link_mesh(scene, name, bm, mat, smooth=True)


# ---------------------------------------------------------------------------
# Asset 1: Master 55x55 Architectural Walnut & Anodized Black Atlas (1024x1024)
# ---------------------------------------------------------------------------

def render_master_atlas():
    """
    Exact Kit Sheet #1 profile on 55x55 grid (x,y in [-27.5, +27.5]):
    - 2.00..2.85: soft Cycles AO drop shadow
    - 2.85..3.52: stepped matte-black anodized outer lip (#222224)
    - 3.52..7.25: WIDE quarter-sawn dark smoked espresso walnut plank (real scanned wood!)
    - 7.25..8.58: TWO-STEP architectural matte-black anodized inner bezel (Kit Sheet #1!)
    - 8.58..9.00: refined satin antique-brass inner hairline accent
    - Clean mitered corners (no double mini-brackets fighting the sculpted overhanging clasps!)
    """
    scene = reset_scene()
    scene.cycles.samples = 72
    setup_camera_and_lights(scene, ortho_scale=55.0, res_x=1024, res_y=1024)

    # Ring shadow catcher strictly outside 9..46 center void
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

    mat_wood_h = make_espresso_walnut_material("Wood_H", rotate_90=False, scale=(0.020, 0.064, 1.0))
    mat_wood_v = make_espresso_walnut_material("Wood_V", rotate_90=True,  scale=(0.020, 0.064, 1.0))
    mat_black_out  = make_anodized_black_material("AnodOuterV4", brightness=0.72, roughness=0.38)
    mat_black_step = make_anodized_black_material("AnodStep1V4", brightness=0.82, roughness=0.36)
    mat_black_step2 = make_anodized_black_material("AnodStep2V4", brightness=0.52, roughness=0.44)
    mat_black_deep = make_anodized_black_material("AnodGrooveV4", brightness=0.14, roughness=0.62)
    mat_brass  = make_antique_brass_material("BrassPin", dark_factor=0.92)

    # Deep jet-black chassis floor forming razor-sharp black accent grooves on BOTH sides of walnut!
    make_mitered_ring(scene, "ChassisBase", 24.85, 18.50, 0.04, 0.52, mat_black_deep, mat_black_deep, bevel=0.05, segments=1)
    # BOLD unmistakable outer matte-black anodized aluminum frame rail (2.65..3.62 -> r = 24.85..23.88)
    make_mitered_ring(scene, "OuterAnodLip", 24.85, 23.88, 0.12, 1.48, mat_black_out, mat_black_out, bevel=0.22, segments=3)
    # Dark black seam recess between outer anodized lip & walnut (3.62..3.82) -> exposed ChassisBase
    # Rich bold-grain quarter-sawn dark smoked espresso walnut beam (3.82..7.08 -> r = 23.68..20.42)
    make_mitered_ring(scene, "WalnutBeam", 23.68, 20.42, 0.25, 1.96, mat_wood_h, mat_wood_v, bevel=0.30, segments=3)
    # Dark black seam recess between walnut & inner anodized step (7.08..7.28) -> exposed ChassisBase
    # BOLD TWO-STEP architectural matte-black anodized inner bezel (7.28..8.58 -> r = 20.22..18.92, Kit Sheet #1!)
    make_mitered_ring(scene, "InnerAnodStep1", 20.22, 19.48, 0.18, 1.56, mat_black_step, mat_black_step, bevel=0.18, segments=2)
    make_mitered_ring(scene, "InnerAnodStep2", 19.48, 18.92, 0.14, 1.18, mat_black_step2, mat_black_step2, bevel=0.14, segments=2)
    # Subtle satin antique-brass hairline inner accent (8.58..9.00 -> r = 18.92..18.50)
    make_mitered_ring(scene, "InnerBrassPin", 18.92, 18.50, 0.15, 1.28, mat_brass, mat_brass, bevel=0.09, segments=2)

    out_png = os.path.join(RENDER_TMP, "atlas.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    return out_png


# ---------------------------------------------------------------------------
# Asset 2: Overhanging Sculpted Cast Antique-Brass Corner Clasps (256x256 x4)
# ---------------------------------------------------------------------------

def render_corner_hardware():
    """Velvety satin cast antique-brass L-clasp directly matching Kit Sheet #1."""
    out_paths = {}
    for code, sx, sy in [("tl", 1, 1), ("tr", -1, 1), ("bl", 1, -1), ("br", -1, -1)]:
        scene = reset_scene()
        scene.cycles.samples = 72
        setup_camera_and_lights(scene, ortho_scale=20.0, res_x=256, res_y=256)
        add_shadow_catcher(scene, 20.0, 20.0, z=0.0)

        mat_brass    = make_antique_brass_material("BrassClasp", dark_factor=1.02)
        mat_brass_hi = make_antique_brass_material("BrassDiamond", dark_factor=1.10)
        mat_bronze   = make_dark_bronze_material("BronzeFiligree")
        mat_black    = make_anodized_black_material("ClaspUnder", brightness=0.65, roughness=0.46)

        def pt(u, v):
            return (sx * (-8.2 + u), sy * (8.2 - v))

        def poly(name, local_pts, z0, z1, mat, bevel=0.14, seg=2):
            pts = [pt(u, v) for (u, v) in local_pts]
            if sx * sy < 0:
                pts.reverse()
            return make_extruded_poly(scene, name, pts, z0, z1, mat, bevel=bevel, segments=seg)

        # Dark cast underside riser
        base_shape = [
            (0.0, 0.0), (16.4, 0.0), (15.2, 1.7), (13.2, 4.1), (8.0, 4.1),
            (8.0, 8.0), (4.1, 8.0), (4.1, 13.2), (1.7, 15.2), (0.0, 16.4)
        ]
        poly("UnderPlate", base_shape, 0.06, 0.48, mat_black, bevel=0.10, seg=2)

        # Main stepped cast antique-brass L-bracket (bold readable Kit Sheet #1 silhouette)
        brass_shape = [
            (0.18, 0.18), (16.1, 0.18), (14.95, 1.75), (12.95, 3.92), (7.85, 3.92),
            (7.85, 7.85), (3.92, 7.85), (3.92, 12.95), (1.75, 14.95), (0.18, 16.1)
        ]
        poly("MainClasp", brass_shape, 0.35, 1.38, mat_brass, bevel=0.24, seg=3)

        # Deep oxidized bronze engraved filigree panels along both wings
        h_inlay = [(7.8, 1.05), (13.9, 1.05), (12.3, 2.95), (7.8, 2.95)]
        v_inlay = [(1.05, 7.8), (2.95, 7.8), (2.95, 12.3), (1.05, 13.9)]
        poly("H_Inlay", h_inlay, 1.18, 1.44, mat_bronze, bevel=0.06, seg=1)
        poly("V_Inlay", v_inlay, 1.18, 1.44, mat_bronze, bevel=0.06, seg=1)

        # Crisp geometric Warcraft-ProArt chevrons inside filigree channel
        h_c1 = [(8.45, 1.35), (10.55, 1.35), (9.50, 2.65)]
        h_c2 = [(10.85, 2.65), (11.80, 1.35), (12.75, 2.65)]
        v_c1 = [(1.35, 8.45), (2.65, 9.50), (1.35, 10.55)]
        v_c2 = [(2.65, 10.85), (1.35, 11.80), (2.65, 12.75)]
        poly("H_Chev1", h_c1, 1.36, 1.66, mat_brass, bevel=0.05, seg=2)
        poly("H_Chev2", h_c2, 1.36, 1.66, mat_brass, bevel=0.05, seg=2)
        poly("V_Chev1", v_c1, 1.36, 1.66, mat_brass, bevel=0.05, seg=2)
        poly("V_Chev2", v_c2, 1.36, 1.66, mat_brass, bevel=0.05, seg=2)

        # Raised square collar + deep bronze well + bold 4-facet pyramidal diamond boss
        poly("CornerCollar", [(0.9, 0.9), (7.2, 0.9), (7.2, 7.2), (0.9, 7.2)], 1.18, 1.68, mat_brass, bevel=0.18, seg=2)
        poly("CornerWell",   [(1.6, 1.6), (6.5, 1.6), (6.5, 6.5), (1.6, 6.5)], 1.44, 1.74, mat_bronze, bevel=0.08, seg=1)

        dx, dy = pt(4.05, 4.05)
        bm = bmesh.new()
        r_d = 2.25
        v_e = bm.verts.new((dx + r_d, dy, 1.66))
        v_n = bm.verts.new((dx, dy + r_d, 1.66))
        v_w = bm.verts.new((dx - r_d, dy, 1.66))
        v_s = bm.verts.new((dx, dy - r_d, 1.66))
        v_p = bm.verts.new((dx, dy, 2.90))
        bm.faces.new((v_e, v_n, v_p)); bm.faces.new((v_n, v_w, v_p))
        bm.faces.new((v_w, v_s, v_p)); bm.faces.new((v_s, v_e, v_p))
        bm.faces.new((v_s, v_w, v_n, v_e))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.09, segments=2, affect="EDGES", clamp_overlap=True)
        link_mesh(scene, "CornerDiamond", bm, mat_brass_hi, smooth=False)

        # 3 subtle brass micro-rivets
        for idx, (ru, rv) in enumerate([(6.75, 6.75), (14.45, 1.15), (1.15, 14.45)]):
            rx, ry = pt(ru, rv)
            make_rivet(scene, f"Riv_{idx}", rx, ry, 1.36, 0.44, 0.28, mat_brass_hi)

        out_png = os.path.join(RENDER_TMP, f"corner_{code}.png")
        scene.render.filepath = out_png
        bpy.ops.render.render(write_still=True)
        out_paths[code] = out_png
    return out_paths


# ---------------------------------------------------------------------------
# Asset 3: Smoked Obsidian-Espresso Satin Panel Fill (512x512)
# ---------------------------------------------------------------------------

def render_panel_surface():
    scene = reset_scene()
    scene.cycles.samples = 48
    setup_camera_and_lights(scene, ortho_scale=20.0, res_x=512, res_y=512)

    mat_panel = make_anodized_black_material("Mat_PanelSatinV2", brightness=2.2, roughness=0.46)
    nt = mat_panel.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    for link in list(bsdf.inputs["Base Color"].links):
        nt.links.remove(link)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (0.04, 0.28, 1.0)
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = load_image("black_walnut_veneer_01/Diffuse.jpg", "sRGB")
    nt.links.new(mp.outputs["Vector"], tex.inputs["Vector"])

    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"; mix.blend_type = "MIX"; mix.inputs["Factor"].default_value = 0.22
    mix.inputs["A"].default_value = (0.045, 0.038, 0.032, 1.0)
    mul = nt.nodes.new("ShaderNodeMix")
    mul.data_type = "RGBA"; mul.blend_type = "MULTIPLY"; mul.inputs["Factor"].default_value = 1.0
    mul.inputs["B"].default_value = (0.11, 0.075, 0.050, 1.0)
    nt.links.new(tex.outputs["Color"], mul.inputs["A"])
    nt.links.new(mul.outputs["Result"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])

    make_beveled_box(scene, "PanelSlab", -10.5, -10.5, 10.5, 10.5, 0.0, 0.4, mat_panel, bevel=0.0, segments=1)
    mat_wall = make_anodized_black_material("VignetteWall", brightness=0.3, roughness=0.9)
    make_mitered_ring(scene, "VignetteFrame", 12.0, 9.95, 0.4, 2.2, mat_wall, mat_wall, bevel=0.05, segments=1)

    out_png = os.path.join(RENDER_TMP, "panel.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    return out_png


# ---------------------------------------------------------------------------
# Asset 4: Diamond-Chamfered Title Plaque (512x128 -> L/M/R)
# ---------------------------------------------------------------------------

def render_title_plaque():
    scene = reset_scene()
    scene.cycles.samples = 64
    setup_camera_and_lights(scene, ortho_scale=40.0, res_x=512, res_y=128)
    add_shadow_catcher(scene, 40.0, 10.0, z=0.0)

    mat_brass  = make_antique_brass_material("PlaqueBrassV2", dark_factor=1.02)
    mat_bronze = make_dark_bronze_material("PlaqueBronzeV2")
    mat_face   = make_anodized_black_material("PlaqueFaceV2", brightness=1.12, roughness=0.42)

    outer_hex = [
        (-18.6, 0.0), (-15.0, -3.75), (15.0, -3.75),
        (18.6, 0.0),  (15.0, 3.75),   (-15.0, 3.75),
    ]
    make_extruded_poly(scene, "PlaqueOuterBrass", outer_hex, 0.12, 1.35, mat_brass, bevel=0.22, segments=3)

    step_hex = [
        (-17.1, 0.0), (-14.2, -2.95), (14.2, -2.95),
        (17.1, 0.0),  (14.2, 2.95),   (-14.2, 2.95),
    ]
    make_extruded_poly(scene, "PlaqueBronzeStep", step_hex, 1.15, 1.45, mat_bronze, bevel=0.10, segments=2)

    inner_hex = [
        (-16.1, 0.0), (-13.6, -2.55), (13.6, -2.55),
        (16.1, 0.0),  (13.6, 2.55),   (-13.6, 2.55),
    ]
    make_extruded_poly(scene, "PlaqueFace", inner_hex, 1.25, 1.56, mat_face, bevel=0.10, segments=2)

    make_rivet(scene, "PlaqueRivL", -14.75, 0.0, 1.55, 0.36, 0.24, mat_brass)
    make_rivet(scene, "PlaqueRivR",  14.75, 0.0, 1.55, 0.36, 0.24, mat_brass)

    out_png = os.path.join(RENDER_TMP, "plaque_full.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    return out_png


# ---------------------------------------------------------------------------
# Asset 5, 6, 7: Kit-Sheet #4 Action Button Sockets (Clean Matte-Black + Brass Slotted Rim)
# ---------------------------------------------------------------------------

def render_action_button_kit():
    paths = {}

    # 5A: Deep Matte Charcoal Recessed Empty Socket Well (Kit Sheet #4a: exact 37x37 well contour!)
    scene = reset_scene()
    scene.cycles.samples = 56
    setup_camera_and_lights(scene, ortho_scale=20.0, res_x=256, res_y=256)
    mat_floor = make_anodized_black_material("SlotFloorV4", brightness=0.28, roughness=0.58)
    mat_wall  = make_anodized_black_material("SlotWallV4",  brightness=1.12, roughness=0.38)
    mat_notch = make_anodized_black_material("SlotNotchV4", brightness=0.68, roughness=0.44)

    make_beveled_box(scene, "WellFloor", -10.2, -10.2, 10.2, 10.2, 0.0, 0.22, mat_floor, bevel=0.0, segments=1)
    # Crisp architectural outer anodized rim right at the 37x37 perimeter so empty sockets match slotted icon size!
    make_mitered_ring(scene, "WellWall", 10.15, 8.78, 0.18, 1.42, mat_wall, mat_wall, bevel=0.22, segments=3)
    # 4 subtle CNC micro corner notches
    for sx in (-1, 1):
        for sy in (-1, 1):
            pts = [(sx * 8.85, sy * 8.85), (sx * 6.95, sy * 8.85), (sx * 8.85, sy * 6.95)]
            if sx * sy < 0:
                pts.reverse()
            make_extruded_poly(scene, f"Notch_{sx}_{sy}", pts, 0.22, 0.56, mat_notch, bevel=0.05, segments=1)

    p_well = os.path.join(RENDER_TMP, "slot_well.png")
    scene.render.filepath = p_well
    bpy.ops.render.render(write_still=True)
    paths["well"] = p_well

    # 5B: Precision-Flush Matte-Black Anodized Slot Collar strictly within 43/55 cell pitch!
    # Outer edge sits at u=6.3 (r=21.2) -> ZERO overlap between adjacent Row 1 & Row 2 buttons!
    # Inner well sits at u=9.5 (r=18.0) -> EXACT match to slotted iconRim footprint!
    scene = reset_scene()
    scene.cycles.samples = 56
    setup_camera_and_lights(scene, ortho_scale=55.0, res_x=256, res_y=256)

    mat_anod_out = make_anodized_black_material("SlotOutV3", brightness=1.05, roughness=0.40)
    mat_anod_in  = make_anodized_black_material("SlotInV3",  brightness=1.42, roughness=0.36)
    mat_recess   = make_anodized_black_material("SlotRecV3", brightness=0.32, roughness=0.54)

    # Outer micro-seam strictly inside 43-unit cell pitch (6.2..7.0 -> r=21.3..20.5)
    make_mitered_ring(scene, "SlotSeam", 21.3, 20.5, 0.08, 0.80, mat_recess, mat_recess, bevel=0.10, segments=2)
    # Main crisp beveled matte-black anodized collar (7.0..8.9 -> r=20.5..18.6)
    make_mitered_ring(scene, "SlotCollar", 20.5, 18.6, 0.16, 1.48, mat_anod_out, mat_anod_out, bevel=0.22, segments=3)
    # Fine machined inner rim lip (8.9..9.6 -> r=18.6..17.9)
    make_mitered_ring(scene, "SlotLip", 18.6, 17.9, 0.14, 1.30, mat_anod_in, mat_anod_in, bevel=0.12, segments=2)

    p_bezel = os.path.join(RENDER_TMP, "slot_bezel.png")
    scene.render.filepath = p_bezel
    bpy.ops.render.render(write_still=True)
    paths["bezel"] = p_bezel

    # 5C: Machined Satin Antique-Brass Slotted Spell Icon Frame (Kit Sheet #4b — ONLY shown when slotted!)
    scene = reset_scene()
    scene.cycles.samples = 64
    setup_camera_and_lights(scene, ortho_scale=20.0, res_x=256, res_y=256)
    mat_brass = make_antique_brass_material("IconRimBrassV2", dark_factor=1.05)
    mat_dark  = make_anodized_black_material("IconRimDarkV2", brightness=0.55, roughness=0.44)

    # Clean chamfered dark seat + satin brushed antique-brass square bezel (Kit Sheet #4b!)
    make_mitered_ring(scene, "IconOuterDark", 9.95, 9.25, 0.10, 0.72, mat_dark, mat_dark, bevel=0.08, segments=2)
    make_mitered_ring(scene, "IconBrassRim",  9.38, 8.38, 0.22, 1.08, mat_brass, mat_brass, bevel=0.18, segments=3)

    p_icon = os.path.join(RENDER_TMP, "icon_rim.png")
    scene.render.filepath = p_icon
    bpy.ops.render.render(write_still=True)
    paths["icon_rim"] = p_icon

    return paths


# ---------------------------------------------------------------------------
# Asset 8: Satin Cast-Brass Cradle Endcaps (128x256) + 3D Walnut Cradle Rail (512x128)
# ---------------------------------------------------------------------------

def render_cradle_hardware():
    paths = {}
    # 8A: Calibrated satin cast antique-brass endcaps (Kit Sheet #4: p50=[112,85,52], p90=[155,124,85]!)
    for side, sx in (("l", -1), ("r", 1)):
        scene = reset_scene()
        scene.cycles.samples = 64
        setup_camera_and_lights(scene, ortho_scale=20.0, res_x=128, res_y=256)
        add_shadow_catcher(scene, 10.0, 20.0, z=0.0)

        mat_brass  = make_antique_brass_material("CradleBrassV2", dark_factor=0.92)
        mat_bronze = make_dark_bronze_material("CradleBronzeV2")
        mat_black  = make_anodized_black_material("CradleBlackV2", brightness=0.65, roughness=0.46)

        def pt(x, y):
            return (sx * x, y)

        def poly(name, lpts, z0, z1, mat, bevel=0.16, seg=2):
            pts = [pt(x, y) for (x, y) in lpts]
            if sx < 0:
                pts.reverse()
            return make_extruded_poly(scene, name, pts, z0, z1, mat, bevel=bevel, segments=seg)

        outer = [(-2.4, -9.0), (2.0, -9.0), (3.5, -7.2), (3.5, 7.2), (2.0, 9.0), (-2.4, 9.0),
                 (-2.4, 6.2), (-0.5, 5.4), (-0.5, -5.4), (-2.4, -6.2)]
        poly("EndOuter", outer, 0.06, 0.45, mat_black, bevel=0.10, seg=2)

        body = [(-2.2, -8.8), (1.85, -8.8), (3.3, -7.0), (3.3, 7.0), (1.85, 8.8), (-2.2, 8.8),
                (-2.2, 6.35), (-0.35, 5.55), (-0.35, -5.55), (-2.2, -6.35)]
        poly("EndBrass", body, 0.35, 1.32, mat_brass, bevel=0.22, seg=3)

        spine = [(0.55, -5.6), (2.15, -5.0), (2.15, 5.0), (0.55, 5.6)]
        poly("EndSpine", spine, 1.12, 1.40, mat_bronze, bevel=0.08, seg=2)

        ridge = [(1.08, -4.3), (1.62, -3.9), (1.62, 3.9), (1.08, 4.3)]
        poly("EndRidge", ridge, 1.32, 1.58, mat_brass, bevel=0.06, seg=2)

        for ry in (-7.45, 7.45):
            rx, _ = pt(0.65, ry)
            make_rivet(scene, f"EndRiv_{ry}", rx, ry, 1.30, 0.45, 0.26, mat_brass)

        out_png = os.path.join(RENDER_TMP, f"cradle_end_{side}.png")
        scene.render.filepath = out_png
        bpy.ops.render.render(write_still=True)
        paths[side] = out_png

    # 8B: Dedicated 3D Walnut + Bold Matte-Black Anodized TOP & BOTTOM Cradle Planks (512x64 each)
    for part, y_flip in (("top", 1.0), ("bot", -1.0)):
        scene = reset_scene()
        scene.cycles.samples = 56
        setup_camera_and_lights(scene, ortho_scale=32.0, res_x=512, res_y=64)
        mat_wood  = make_espresso_walnut_material(f"CradlePlankWood_{part}", rotate_90=False, scale=(0.020, 0.064, 1.0))
        mat_black = make_anodized_black_material(f"CradlePlankBlack_{part}", brightness=0.72, roughness=0.38)
        mat_deep  = make_anodized_black_material(f"CradlePlankDeep_{part}", brightness=0.14, roughness=0.62)

        # World height 4.0 (-2..+2): Bold outer black anodized lip (0.78u) + seam + bold walnut (2.24u) + seam + inner black step (0.82u)
        make_beveled_box(scene, "Back", -16.5, -2.0, 16.5, 2.0, 0.04, 0.45, mat_deep, bevel=0.0, segments=1)
        def yband(a, b):
            if y_flip > 0:
                return 2.0 - b, 2.0 - a
            return -2.0 + a, -2.0 + b

        y0, y1 = yband(0.0, 0.78)
        make_beveled_box(scene, "OuterLip",  -16.5, y0, 16.5, y1, 0.12, 1.38, mat_black, bevel=0.14, segments=2)
        y0, y1 = yband(0.90, 3.06)
        make_beveled_box(scene, "WoodPlank", -16.5, y0, 16.5, y1, 0.22, 1.85, mat_wood,  bevel=0.20, segments=3)
        y0, y1 = yband(3.18, 4.00)
        make_beveled_box(scene, "InnerStep", -16.5, y0, 16.5, y1, 0.14, 1.36, mat_black, bevel=0.14, segments=2)

        p_plank = os.path.join(RENDER_TMP, f"cradle_{part}.png")
        scene.render.filepath = p_plank
        bpy.ops.render.render(write_still=True)
        paths[part] = p_plank
    return paths


# ---------------------------------------------------------------------------
# Asset 9 & 10: Satin Map Ring & Crumb Capsule (v2 HDR-safe calibration)
# ---------------------------------------------------------------------------

def render_map_chrome():
    scene = reset_scene()
    scene.cycles.samples = 56
    setup_camera_and_lights(scene, ortho_scale=20.0, res_x=128, res_y=128)
    add_shadow_catcher(scene, 20.0, 20.0, z=0.0)
    mat_brass = make_antique_brass_material("MapRingBrassV2", dark_factor=1.00)
    mat_dark  = make_anodized_black_material("MapRingDarkV2", brightness=0.65, roughness=0.44)

    def make_annulus(name, r_out, r_in, z0, z1, mat, segs=64, bev=0.14):
        bm = bmesh.new()
        out_b, in_b = [], []
        for k in range(segs):
            a = 2.0 * math.pi * k / segs
            ca, sa = math.cos(a), math.sin(a)
            out_b.append(bm.verts.new((r_out * ca, r_out * sa, z0)))
            in_b.append(bm.verts.new((r_in * ca, r_in * sa, z0)))
        faces = [bm.faces.new((out_b[k], out_b[(k+1)%segs], in_b[(k+1)%segs], in_b[k])) for k in range(segs)]
        ret = bmesh.ops.extrude_face_region(bm, geom=faces)
        for e in ret["geom"]:
            if isinstance(e, bmesh.types.BMVert): e.co.z = z1
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bev, segments=2, affect="EDGES", clamp_overlap=True)
        return link_mesh(scene, name, bm, mat, smooth=True)

    make_annulus("RingDarkOuter", 9.0, 7.6, 0.08, 0.72, mat_dark, bev=0.12)
    make_annulus("RingBrass",     8.65, 7.55, 0.35, 1.15, mat_brass, bev=0.16)
    scene.render.filepath = os.path.join(RENDER_TMP, "map_ring.png")
    bpy.ops.render.render(write_still=True)

    scene = reset_scene()
    scene.cycles.samples = 56
    setup_camera_and_lights(scene, ortho_scale=32.0, res_x=256, res_y=64)
    add_shadow_catcher(scene, 32.0, 8.0, z=0.0)
    mat_pill  = make_anodized_black_material("CrumbPillV2", brightness=1.12, roughness=0.42)
    mat_brass = make_antique_brass_material("CrumbBrassV2", dark_factor=1.00)

    c, W, H = 1.1, 15.1, 3.25
    pts = [(-W+c,-H),(W-c,-H),(W,-H+c),(W,H-c),(W-c,H),(-W+c,H),(-W,H-c),(-W,-H+c)]
    make_extruded_poly(scene, "CrumbBody", pts, 0.15, 0.92, mat_pill, bevel=0.18, segments=2)
    make_beveled_box(scene, "CrumbBrassLine", -W+c+0.3, -H-0.05, W-c-0.3, -H+0.34, 0.18, 1.05, mat_brass, bevel=0.06, segments=2)
    make_beveled_box(scene, "CrumbTopLip",    -W+c+0.3, H-0.22,  W-c-0.3, H+0.04,  0.18, 0.98, mat_brass, bevel=0.05, segments=2)
    scene.render.filepath = os.path.join(RENDER_TMP, "map_crumb.png")
    bpy.ops.render.render(write_still=True)


def main():
    print("[EspressoStudio v2] 1/6 Rendering Kit-Sheet-calibrated 55x55 atlas (1024x1024)...")
    render_master_atlas()
    print("[EspressoStudio v2] 2/6 Rendering 4 velvety satin cast-brass corner clasps (256x256 x4)...")
    render_corner_hardware()
    print("[EspressoStudio v2] 3/6 Rendering smoked obsidian-espresso panel fill (512x512)...")
    render_panel_surface()
    print("[EspressoStudio v2] 4/6 Rendering diamond-chamfered title plaque (512x128)...")
    render_title_plaque()
    print("[EspressoStudio v2] 5/6 Rendering Kit Sheet #4 clean anodized sockets & brass slotted rim...")
    render_action_button_kit()
    print("[EspressoStudio v2] 6/6 Rendering satin brass cradle endcaps, 3D walnut rail & map chrome...")
    render_cradle_hardware()
    render_map_chrome()
    print("[EspressoStudio v2] ALL BLENDER v2 RENDERS COMPLETE ->", RENDER_TMP)


if __name__ == "__main__":
    main()
