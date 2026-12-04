# 自分(ハンマーで地形を壊す人)の形・骨・動き(待機・走る・叩く)。render.py が build(kit) を呼ぶ。右(+X)を向く。左向きは Godot の flip_h。
# 部品は丸・角の丸い箱・筒で、骨に親子付けする(重みは使わない)。ハンマーは手前の手の先の骨 tool_n に付け、手首として回す。
# 写し元: knock-chain の art_src/player.py(コミット 242bcba)。安全帽・ハンマー・tool_n の骨と、叩くの動きを足した。
from palette import PALETTE as P

NEAR, FAR = -0.2, 0.2  # 手前と奥の手足の奥行き(m)

BONES = [
    ("hips", None, (0, 0.92), (0, 1.02), 0),
    ("spine", "hips", (0, 1.02), (0, 1.42), 0),
    ("head", "spine", (0, 1.46), (0, 1.72), 0),
    ("arm_n", "spine", (0, 1.38), (0, 1.12), NEAR),
    ("fore_n", "arm_n", (0, 1.12), (0, 0.88), NEAR),
    ("tool_n", "fore_n", (0, 0.88), (0, 0.8), NEAR),
    ("arm_f", "spine", (0, 1.38), (0, 1.12), FAR),
    ("fore_f", "arm_f", (0, 1.12), (0, 0.88), FAR),
    ("thigh_n", "hips", (0, 0.92), (0, 0.5), NEAR / 2),
    ("shin_n", "thigh_n", (0, 0.5), (0, 0.1), NEAR / 2),
    ("thigh_f", "hips", (0, 0.92), (0, 0.5), FAR / 2),
    ("shin_f", "thigh_f", (0, 0.5), (0, 0.1), FAR / 2),
]


def _dark(hexcol, k=0.78):
    h = hexcol.lstrip("#")
    return "#" + "".join(f"{round(int(h[i:i + 2], 16) * k):02X}" for i in (0, 2, 4))


def build(kit):
    rig = kit.Rig(BONES)
    s = kit.shape
    # 胴と頭(髪の代わりに安全帽)
    rig.attach(s("box", "pelvis", (0.36, 0.34, 0.2), (0, 0, 0.95), P["pants"]), "hips")
    rig.attach(s("box", "torso", (0.4, 0.38, 0.46), (0.01, 0, 1.22), P["shirt"]), "spine")
    rig.attach(s("ball", "head", (0.19, 0.18, 0.19), (0.02, 0, 1.6), P["skin"]), "head")
    rig.attach(s("ball", "helmet", (0.21, 0.2, 0.14), (0.0, 0, 1.7), P["helmet"]), "head")
    rig.attach(s("cyl", "brim", (0.25, 0.035), (0.04, 0, 1.665), P["helmet"]), "head")
    rig.attach(s("ball", "eye", (0.025, 0.02, 0.045), (0.17, -0.07, 1.6), P["eye"], line=None), "head")
    # 手足(奥を先に。手前ほど明るい)
    for side, y in (("f", FAR), ("n", NEAR)):
        shirt = P["shirt"] if side == "n" else _dark(P["shirt"])
        pants = P["pants"] if side == "n" else _dark(P["pants"])
        glove = P["glove"] if side == "n" else _dark(P["glove"])
        rig.attach(s("box", f"uarm_{side}", (0.13, 0.13, 0.28), (0, y, 1.25), shirt), f"arm_{side}")
        rig.attach(s("box", f"farm_{side}", (0.11, 0.11, 0.2), (0, y, 1.01), P["skin"] if side == "n" else _dark(P["skin"])), f"fore_{side}")
        rig.attach(s("ball", f"glove_{side}", (0.12, 0.11, 0.11), (0.02, y, 0.86), glove), f"fore_{side}")
        rig.attach(s("box", f"thigh_{side}", (0.17, 0.16, 0.4), (0, y / 2, 0.72), pants), f"thigh_{side}")
        rig.attach(s("box", f"shin_{side}", (0.14, 0.14, 0.36), (0, y / 2, 0.3), pants), f"shin_{side}")
        rig.attach(s("box", f"shoe_{side}", (0.26, 0.16, 0.12), (0.06, y / 2, 0.06), P["shoe"]), f"shin_{side}")
    # ハンマー: 休みの姿勢で柄は手から前(+X)へ水平。手袋が握りを隠す。頭は柄に直角
    rig.attach(s("cyl", "handle", (0.035, 0.72), (0.28, NEAR, 0.86), P["handle"], rot=(0, 90, 0)), "tool_n")
    rig.attach(s("box", "hammer", (0.2, 0.22, 0.38), (0.66, NEAR, 0.86), P["hammer"]), "tool_n")
    # 柄の向き(度、+X から反時計回り)= arm_n + fore_n + tool_n

    legs_stand = {"thigh_n": 18, "shin_n": -22, "thigh_f": -12, "shin_f": -10}
    ready = {"spine": 8, "head": -6, "arm_n": 15, "fore_n": 40, "tool_n": 10, "arm_f": 35, "fore_f": 70}  # 柄 65 度で前に構える
    # 待機(1〜24): 構えて小さく上下
    for f, bob in ((1, 0.0), (7, -0.025), (13, 0.0), (19, -0.025), (25, 0.0)):
        rig.pose(f, {**ready, **legs_stand}, offset=(0, bob - 0.03))
    # 走る(31〜46): 2 歩で 1 周。ハンマーは構えたまま小さく揺れる
    stride = [
        (31, 30, -45, -25, -5, 0.0, 25, 50),
        (35, 5, -90, -5, -40, 0.04, 15, 10),
        (39, -30, -5, 30, -45, 0.0, 5, -40),
        (43, -5, -40, 5, -90, 0.04, 15, -10),
        (47, 30, -45, -25, -5, 0.0, 25, 50),
    ]
    for f, tn, sn, tf, sf, up, an, af in stride:
        rig.pose(f, {"spine": 14, "head": -10, "thigh_n": tn, "shin_n": sn, "thigh_f": tf, "shin_f": sf,
                     "arm_n": an, "fore_n": 45, "tool_n": 5, "arm_f": af, "fore_f": 80}, offset=(0, up - 0.02))
    # 叩く(51〜68): 頭の上へ振りかぶる → 前へ振り下ろす(57 に印 hit)→ 戻る
    base = {"thigh_n": 25, "shin_n": -30, "thigh_f": -20, "shin_f": -5}
    rig.pose(51, {**ready, **base}, offset=(0, -0.03))
    rig.pose(53, {**base, "spine": -4, "arm_n": 120, "fore_n": 20, "tool_n": -40, "arm_f": 90, "fore_f": 40}, offset=(-0.03, -0.03))
    rig.pose(55, {**base, "spine": -10, "head": 6, "arm_n": 195, "fore_n": 25, "tool_n": -60, "arm_f": 150, "fore_f": 30},
             offset=(-0.06, -0.04))
    rig.pose(57, {**base, "spine": 25, "head": -12, "arm_n": 80, "fore_n": 15, "tool_n": -125, "arm_f": -10, "fore_f": 60,
                  "thigh_n": 40, "shin_n": -15}, offset=(0.12, -0.12))
    rig.pose(61, {**base, "spine": 23, "head": -10, "arm_n": 75, "fore_n": 15, "tool_n": -125, "arm_f": -5, "fore_f": 65,
                  "thigh_n": 38, "shin_n": -18}, offset=(0.1, -0.11))
    rig.pose(69, {**ready, **base}, offset=(0, -0.03))

    return {
        "size_px": (256, 256),
        "center_m": (0.1, 1.2),  # 画の中心(3.2 m 四方)。足元(0, 0)は下から 32 px
        "pivot_m": (0.0, 0.0),
        "animations": {
            "idle": {"start": 1, "end": 24, "step": 2, "loop": True},
            "run": {"start": 31, "end": 46, "step": 2, "loop": True},
            "smash": {"start": 51, "end": 68, "step": 2, "loop": False, "marks": {"hit": 57}},
        },
    }
