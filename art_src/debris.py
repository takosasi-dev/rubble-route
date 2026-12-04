# 破片の絵(材料ごと。いまは土とれんが)。1 マス(1 m 四方の板)を台本で割り、1 コマ = 1 かけら で描き出す。render.py が build(kit) を呼ぶ。
# 割り方: 種を固定した点で板をボロノイの形に割る(点どうしの垂直二等分面で bmesh.ops.bisect_plane → 穴を holes_fill)。
# Cell Fracture は Blender 4.2 に同梱されていない(拡張機能)ため使わない。かけらは少し傾けて、切り口の面も見せる。
import math
import random

import bmesh
import bpy
from mathutils import Euler, Vector

from palette import PALETTE as P

PIECES = 6  # 1 マスから出るかけらの数
KINDS = {
    # 材料: (種, 動きの最初のコマ, 角の丸め, 丸めの段, なめらか)。土は丸い塊、れんがは角ばった欠片
    "dirt": (11, 1, 0.05, 3, True),
    "brick": (23, 11, 0.012, 1, False),
}
SLAB = (1.0, 0.36, 1.0)  # 割る前の板(幅・奥行き・高さ、m)


def _points(rnd):
    """板の中の点。近すぎる点は捨てる(かけらの大きさをそろえる)。"""
    pts = []
    while len(pts) < PIECES:
        p = Vector((rnd.uniform(-0.42, 0.42), 0.0, rnd.uniform(-0.42, 0.42)))
        if all((p - q).length >= 0.3 for q in pts):
            pts.append(p)
    return pts


def _piece(pts, i, bevel, segs, rnd):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(SLAB), verts=bm.verts)
    for j, q in enumerate(pts):
        if j == i:
            continue
        # i の側を残す(法線の向き = j の側を消す)
        bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=1e-5,
                               plane_co=(pts[i] + q) / 2, plane_no=(q - pts[i]).normalized(), clear_outer=True)
        holes = [e for e in bm.edges if e.is_boundary]
        if holes:
            bmesh.ops.holes_fill(bm, edges=holes, sides=0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bmesh.ops.bevel(bm, geom=bm.verts[:] + bm.edges[:], offset=bevel, segments=segs, affect="EDGES", profile=0.5,
                    clamp_overlap=True)
    center = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
    bmesh.ops.translate(bm, vec=-center, verts=bm.verts)
    tilt = Euler((math.radians(rnd.uniform(-35, 35)), math.radians(rnd.uniform(0, 360)), math.radians(rnd.uniform(-35, 35))))
    bmesh.ops.rotate(bm, cent=(0, 0, 0), matrix=tilt.to_matrix(), verts=bm.verts)
    return bm


def build(kit):
    animations = {}
    for kind, (seed, first, bevel, segs, smooth) in KINDS.items():
        rnd = random.Random(seed)
        pts = _points(rnd)
        for i in range(PIECES):
            me = bpy.data.meshes.new(f"{kind}_{i}")
            bm = _piece(pts, i, bevel, segs, rnd)
            bm.to_mesh(me)
            bm.free()
            obj = bpy.data.objects.new(me.name, me)
            bpy.context.scene.collection.objects.link(obj)
            for poly in me.polygons:
                poly.use_smooth = smooth
            me.materials.append(kit.toon(P[kind]))
            kit.outline(obj, P["line"], width_m=0.022)
            # このかけらのコマだけ写す(他のコマでは隠す)
            frame = first + i
            for f, hide in ((0, True), (frame, False), (frame + 1, True)):
                obj.hide_render = hide
                obj.keyframe_insert("hide_render", frame=f)
        animations[kind] = {"start": first, "end": first + PIECES - 1, "step": 1, "loop": False}
    return {
        "size_px": (96, 96),  # 1.2 m 四方(傾けたかけらが枠に収まる)。画面では 48 px
        "center_m": (0.0, 0.0),
        "pivot_m": (0.0, 0.0),
        "animations": animations,
    }
