# Blender で art_src/<物>.py を組み、動きごとに背景透過の連番 PNG を描き出す(トゥーン塗り+裏返した殻の輪郭、真横の平行投影)。
# 使い方: blender --background --factory-startup --python tools/art/render.py -- <出力フォルダ> [<物> ...]
#   物を省くと art_src/ の全部(palette.py と _ で始まる物を除く)。出力は <出力>/<物>/<動き>/0000.png と <出力>/<物>/meta.json。
# 写し元: knock-chain の tools/art/render.py(コミット 242bcba)。縮尺(PX_PER_M)をこのゲームの 1 マスに合わせた。
import importlib.util
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Quaternion, Vector

ROOT = Path(__file__).resolve().parents[2]
ART_SRC = ROOT / "art_src"
sys.path.insert(0, str(ART_SRC))

PX_PER_M = 80  # 描く大きさ(画面の 2 倍)。画面では 1 m = 40 px = 1 マス(TILE_PX)。全部の物で同じにする(共通 §5.2)
FPS = 24  # 動きを作る速さ。描き出しは物ごとの step コマ送り


# ---------- 場面 ----------

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE_NEXT"
    sc.eevee.taa_render_samples = 16
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.image_settings.color_depth = "8"
    sc.view_settings.view_transform = "Standard"  # 材質の色をそのまま写す(Filmic/AgX だと色が寄る)
    sc.view_settings.look = "None"
    sc.render.fps = FPS
    world = bpy.data.worlds.new("world")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.35, 0.35, 0.4, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.6
    sc.world = world
    # 正面やや上からの光(共通 §5.2: 左右反転しても光の向きが変わらない)。光は +Y(奥)へ、下向きに進む
    sun = bpy.data.lights.new("sun", "SUN")
    sun.energy = 3.0
    sun_obj = bpy.data.objects.new("sun", sun)
    sun_obj.rotation_euler = (math.radians(50), 0, math.radians(-12))
    sc.collection.objects.link(sun_obj)
    return sc


def camera(sc, size_px, center_m):
    """真横(-Y から +Y を見る)の平行投影。size_px は (幅, 高さ)、center_m は画の中心の (x, z)。"""
    cam = bpy.data.cameras.new("cam")
    cam.type = "ORTHO"
    w, h = size_px
    cam.ortho_scale = max(w, h) / PX_PER_M
    obj = bpy.data.objects.new("cam", cam)
    obj.location = (center_m[0], -20.0, center_m[1])
    obj.rotation_euler = (math.radians(90), 0, 0)
    sc.collection.objects.link(obj)
    sc.camera = obj
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.resolution_percentage = 100


def to_px(x_m, z_m, size_px, center_m):
    w, h = size_px
    return [round(w / 2 + (x_m - center_m[0]) * PX_PER_M), round(h / 2 - (z_m - center_m[1]) * PX_PER_M)]


# ---------- 材質 ----------

def _lin(hexcol):
    h = hexcol.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple((v / 12.92) if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c) + (1.0,)


_MATS = {}


def toon(hexcol, steps=(0.58, 0.8, 1.0)):
    """影を 3 段に割るトゥーン(Diffuse → Shader to RGB → 段の色 → 元の色に掛ける → 発光)。明るい段で元の色そのもの。"""
    key = (hexcol, steps)
    if key in _MATS:
        return _MATS[key]
    m = bpy.data.materials.new(f"toon_{hexcol}")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    diff = nt.nodes.new("ShaderNodeBsdfDiffuse")
    s2r = nt.nodes.new("ShaderNodeShaderToRGB")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "CONSTANT"
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = 0.0, (steps[0],) * 3 + (1,)
    els[1].position, els[1].color = 0.12, (steps[1],) * 3 + (1,)
    els.new(0.45).color = (steps[2],) * 3 + (1,)
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs[0].default_value = 1.0
    mix.inputs[6].default_value = _lin(hexcol)
    emit = nt.nodes.new("ShaderNodeEmission")
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(diff.outputs[0], s2r.inputs[0])
    nt.links.new(s2r.outputs[0], ramp.inputs[0])
    nt.links.new(ramp.outputs[0], mix.inputs[7])
    nt.links.new(mix.outputs[2], emit.inputs[0])
    nt.links.new(emit.outputs[0], out.inputs[0])
    _MATS[key] = m
    return m


def outline_mat(hexcol):
    key = ("outline", hexcol)
    if key in _MATS:
        return _MATS[key]
    m = bpy.data.materials.new(f"outline_{hexcol}")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    emit = nt.nodes.new("ShaderNodeEmission")
    emit.inputs[0].default_value = _lin(hexcol)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(emit.outputs[0], out.inputs[0])
    m.use_backface_culling = True  # 裏返した殻の、こちらを向いた面だけ消える → 縁だけ残る
    _MATS[key] = m
    return m


def outline(obj, hexcol, width_m=0.028):
    """裏返した殻の輪郭(Solidify を外へ・面の向きを逆・2 番目の材質)。"""
    obj.data.materials.append(outline_mat(hexcol))
    mod = obj.modifiers.new("outline", "SOLIDIFY")
    mod.thickness = width_m
    mod.offset = 1.0
    mod.use_flip_normals = True
    mod.material_offset = 1
    mod.use_rim = False


# ---------- 形 ----------

def _link(obj):
    bpy.context.scene.collection.objects.link(obj)
    return obj


def _smooth(obj):
    for p in obj.data.polygons:
        p.use_smooth = True


def shape(kind, name, size, loc, hexcol, line="#1a1420", rot=(0, 0, 0)):
    """kind: "ball"(size = 半径 (x, y, z))・"box"(size = 寸法、角を丸める)・"cyl"(size = (半径, 長さ))。"""
    import bmesh
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    if kind == "ball":
        bmesh.ops.create_uvsphere(bm, u_segments=32, v_segments=16, radius=1.0)
        bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    elif kind == "box":
        bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
        r = min(size) * 0.3
        bmesh.ops.bevel(bm, geom=bm.verts[:] + bm.edges[:], offset=r, segments=4, affect="EDGES", profile=0.5)
    elif kind == "cyl":
        bmesh.ops.create_cone(bm, cap_ends=True, segments=24, radius1=size[0], radius2=size[0], depth=size[1])
    bm.to_mesh(me)
    bm.free()
    obj = _link(bpy.data.objects.new(name, me))
    obj.location = loc
    obj.rotation_euler = [math.radians(a) for a in rot]
    _smooth(obj)
    obj.data.materials.append(toon(hexcol))
    if line:
        outline(obj, line)
    return obj


# ---------- 骨 ----------

class Rig:
    """骨を組み、部品を骨に親子付けし(重みは使わない)、骨を真横から見た面(XZ)の中で回す。"""

    def __init__(self, bones):
        """bones: [(名前, 親 or None, 根元 (x, z), 先 (x, z), 奥行き y)]"""
        arm = bpy.data.armatures.new("rig")
        self.obj = _link(bpy.data.objects.new("rig", arm))
        bpy.context.view_layer.objects.active = self.obj
        bpy.ops.object.mode_set(mode="EDIT")
        for name, parent, head, tail, y in bones:
            b = arm.edit_bones.new(name)
            b.head = (head[0], y, head[1])
            b.tail = (tail[0], y, tail[1])
            b.roll = 0.0
            if parent:
                b.parent = arm.edit_bones[parent]
        bpy.ops.object.mode_set(mode="OBJECT")
        for pb in self.obj.pose.bones:
            pb.rotation_mode = "QUATERNION"

    def attach(self, obj, bone):
        """今の位置のまま、骨の先に親子付けする。"""
        # 世界の位置 = 骨の先の行列 @ 親の逆行列 @ 物の位置。逆行列を骨の先の(休みの姿勢の)行列の逆にすれば、置いた位置のまま付く。
        # 作ったばかりの物の matrix_world はまだ更新されていないので読まない。
        b = self.obj.data.bones[bone]
        obj.parent = self.obj
        obj.parent_type = "BONE"
        obj.parent_bone = bone
        obj.matrix_parent_inverse = (self.obj.matrix_world @ b.matrix_local @ Matrix.Translation((0, b.length, 0))).inverted()

    def pose(self, frame, angles, offset=(0.0, 0.0)):
        """frame の姿勢。angles = {骨: 度}(+ は先が前 = +X へ振れる向き)。offset は根の骨の (x, z) のずれ(m)。"""
        for pb in self.obj.pose.bones:
            deg = angles.get(pb.name, 0.0)
            rest = pb.bone.matrix_local.to_3x3()
            d = pb.bone.tail_local - pb.bone.head_local  # アーマチュアの座標での向き(Bone.vector は骨自身の座標なので使わない)
            sign = 1.0 if d.z >= 0 else -1.0  # 上向きの骨は +Y 回りの + で前へ、下向きの骨は - で前へ
            q_world = Quaternion((0, 1, 0), math.radians(deg) * sign)
            pb.rotation_quaternion = (rest.inverted() @ q_world.to_matrix() @ rest).to_quaternion()
            pb.keyframe_insert("rotation_quaternion", frame=frame)
            if pb.parent is None:
                pb.location = rest.inverted() @ Vector((offset[0], 0.0, offset[1]))
                pb.keyframe_insert("location", frame=frame)


# ---------- 描き出し ----------

def load_thing(name):
    spec = importlib.util.spec_from_file_location(name, ART_SRC / f"{name}.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def render_thing(name, out_root):
    sc = reset()
    _MATS.clear()
    mod = load_thing(name)
    info = mod.build(sys.modules[__name__])  # → {"size_px", "center_m", "pivot_m", "animations": {動き: {start, end, step, loop, marks}}}
    camera(sc, info["size_px"], info["center_m"])
    pivot = to_px(*info["pivot_m"], info["size_px"], info["center_m"])
    meta = {"name": name, "size": list(info["size_px"]), "animations": {}}
    for anim, a in info["animations"].items():
        folder = out_root / name / anim
        folder.mkdir(parents=True, exist_ok=True)
        for old in folder.glob("*.png"):
            old.unlink()
        frames = []
        src = list(range(a["start"], a["end"] + 1, a.get("step", 2)))
        for i, f in enumerate(src):
            sc.frame_set(f)
            sc.render.filepath = str(folder / f"{i:04d}.png")
            bpy.ops.render.render(write_still=True)
            nxt = src[i + 1] if i + 1 < len(src) else a["end"] + 1
            marks = [m for m, mf in a.get("marks", {}).items() if f <= mf < nxt]  # 印はそのコマが受け持つ時刻の範囲で拾う
            frames.append({"pivot": pivot, "marks": marks})
        meta["animations"][anim] = {"fps": FPS / a.get("step", 2), "loop": a["loop"], "frames": frames}
        print(f"RENDER {name}/{anim}: {len(frames)} コマ")
    (out_root / name / "meta.json").write_text(json.dumps(meta, ensure_ascii=False, indent=1), encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not argv:
        print("使い方: blender --background --factory-startup --python tools/art/render.py -- <出力> [<物> ...]")
        sys.exit(2)
    out_root = Path(argv[0]).resolve()
    out_root.mkdir(parents=True, exist_ok=True)
    (out_root / ".gdignore").touch()  # 連番を Godot に取り込ませない
    names = argv[1:] or sorted(p.stem for p in ART_SRC.glob("*.py") if p.stem != "palette" and not p.stem.startswith("_"))
    for n in names:
        render_thing(n, out_root)
    print("RENDER_OK", len(names))


main()
