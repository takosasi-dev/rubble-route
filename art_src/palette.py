# RubbleRoute の色の表(Blender の台本が使う)。ui/kit.gd の PALETTE と同じ値を持つ(共通 §5.2)。変えたら両方を直す。
# 写し元: knock-chain の art_src/palette.py(コミット 242bcba)。色と項目はこのゲームの物(自分の色と、材料 6 種)。
PALETTE = {
    "skin": "#F2C29B",
    "helmet": "#F4B63C",  # 自分の主の色(安全帽)
    "shirt": "#2F8F86",
    "pants": "#3B4A6B",
    "glove": "#E0703A",
    "shoe": "#2A2530",
    "handle": "#9A6A3C",  # ハンマーの柄
    "hammer": "#7E8A99",  # ハンマーの頭
    "line": "#1A1420",  # 輪郭
    "eye": "#1A1420",
    "dirt": "#9B6B43",  # 材料(仕様書 §9.4)
    "brick": "#B84A3A",
    "stone": "#8C8A86",
    "glass": "#9FD8E8",
    "metal": "#A9B4C0",
    "bedrock": "#2B2733",
    "walker": "#7A4FA0",  # 敵 walker(形だけ。Phase 1)
    "exit": "#F4D35E",  # 出口の枠
    "digger": "#B5813A",  # digger(土を掘る)(形だけ。Phase 2)
    "bat": "#4A3A6B",  # bat(飛ぶ)(形だけ。Phase 2)
    "turret": "#5E6B78",  # turret(壁の砲台)(形だけ。Phase 2)
    "armored": "#3F5A4A",  # armored(崩れでしか倒れない)(形だけ。Phase 2)
    "bomber": "#C2553A",  # bomber(樽を投げる)(形だけ。Phase 2)
    "barrel": "#A0522D",  # 樽(形だけ。Phase 2)
    "gem": "#3FE0C5",  # 宝石(形だけ。Phase 2)
    "checkpoint": "#5FBF5F",  # チェックポイントの旗(形だけ。Phase 2)
    "shot": "#FFB347",  # 砲台の弾(形だけ。Phase 2)
    "tell": "#FF4040",  # 撃つ・投げる前の予兆(形だけ。Phase 2)
    "boss_1": "#6E4B3A",  # ボス 1(形だけ。Phase 3)
    "boss_shell": "#A0897A",  # ボス 1 の背の殻
    "boss_2": "#5E8C4A",  # ボス 2 大石蛙(形だけ。Phase 4)
    "boss_3": "#6B5B4E",  # ボス 3 大土竜(形だけ。Phase 4)
    "boss_4": "#4F5D6B",  # ボス 4 鉄の掘削機(形だけ。Phase 4)
    "boss_belly": "#E8D9A8",  # ボス 2・3 の目・腹・爪
}
