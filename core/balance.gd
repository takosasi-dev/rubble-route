# 調整値。数値はここだけに置く(INV-7)。仕様書 §9.11 の初期値に、Phase 1 で足した値(動き・敵・演出)を足した。
# 根拠の無い値は「仮」。依頼者が遊んで決め、§8.2 に書く。
# 写し元: knock-chain の core/balance.gd(コミット 242bcba)。
extends RefCounted

const TICK_HZ := 120
const DT := 1.0 / TICK_HZ
const MAX_STEPS_PER_FRAME := 8
const TILE_PX := 40  # 1 マス = 1 m = 40 px(絵の縮尺 render.py の PX_PER_M 80 の半分)

# --- 仕様書 §9.11 ---
const CHARGE_TICKS := 40  # これを超えて押してから離すと溜め叩き
const FLOOD_LIMIT := 600  # 支えの探索の上限(マス)
const COLLAPSE_WARN_TICKS := 36  # 揺れの長さ(0.3 秒)。ヒットストップの間は数えない
const CHUNK_G := 2400.0  # 塊の落ちる加速(px/s²)
const CHUNK_MAX_SPEED := 1600.0
const JUMP_CELLS := 2  # 跳べる高さ(出口の検査にも使う)
const HITSTOP_SMASH := 2
const HITSTOP_CHARGED := 6
const HITSTOP_LAND_CELLS := 10  # 着地した塊の 10 マスごとに +1
const HITSTOP_MAX := 12
const SHAKE_PER_CELL := 0.4  # 着地の揺れ(px / マス)
const PLAYER_HP := 5

# --- 材料(仕様書 §9.4)。添字 = 材料の番号 ---
const DURABILITY := [0, 1, 2, 2, 1, 0, 0]  # 0 空 / 1 土 / 2 れんが / 3 石 / 4 ガラス / 5 金属 / 6 岩盤(5・6 は壊れない)
# 面の png の色(小文字の rrggbb)→ 材料。表に無い色は読み込まない(§9.7)
const TERRAIN_COLORS := {
	"ffffff": 0, "8b5a2b": 1, "c0392b": 2, "808080": 3, "7fdbff": 4, "c0c0c0": 5, "000000": 6,
}

# --- 自分(仮。Phase 1 で足した) ---
const PLAYER_W := 28.0  # 当たりの幅(px)。絵からは作らない(共通 §3)
const PLAYER_H := 68.0  # 当たりの高さ(1.7 マス)
const RUN_SPEED := 260.0
const GROUND_ACCEL := 3000.0
const AIR_ACCEL := 2000.0
const GRAVITY := 3000.0
const JUMP_SPEED := 760.0  # 頂点は約 2.4 マス(JUMP_CELLS の 2 マスは越え、3 マスは越えない)
const JUMP_RELEASE_SPEED := 300.0  # 跳び上がりの途中で離すと、上向きの速さをここまで落とす(押す長さで高さが変わる)
const MAX_FALL := 900.0
const SMASH_COOLDOWN_TICKS := 16  # 叩いてから次に叩けるまで
const SMASH_ANIM_TICKS := 30  # 叩く絵を出す長さ
const HURT_INVULN_TICKS := 90  # 当たった後、当たらない長さ
const KNOCK_VX := 300.0  # 敵に触れた時に飛ばされる速さ
const KNOCK_VY := -420.0

# --- 敵(仮) ---
const WALKER_W := 32.0
const WALKER_H := 36.0
const WALKER_SPEED := 50.0
const WALKER_HP := 2  # 叩いて 2 回(§9.9)

# --- 画面(ui が読む。仮) ---
const SHAKE_MAX := 10.0  # 着地の揺れの上限(px)
const SHAKE_CHARGED := 3.0  # 溜め叩きが当たった時の揺れ
const SHAKE_MS := 260
const SHAKE_SCALE := 1.0  # 揺れの強さ。0 で揺らさない(起動引数 --shake=0 / 0.5 / 1 で変えられる)
const FLASH_ON := true  # 白い光(起動引数 --flash=0 で切る)
const FLASH_MS := 70
const WARN_JITTER_PX := 2.0  # 揺れている塊の震え
const DEBRIS_PER_TILE := 6
const DEBRIS_LIFETIME := 0.7
const SFX_DB := -6.0
const LAND_DB_PER_CELL := 0.3  # 着地の音を塊の大きさで大きくする(上限 LAND_DB_MAX)
const LAND_DB_MAX := 6.0
const DOWN_RESTART_SECONDS := 1.5  # 体力 0 から最初に戻るまで
const RESTART_HOLD_SECONDS := 0.6  # restart の長押し
const SMOKE_STEPS_PER_FRAME := 2000  # --smoke は時計を待たずに進める
const PHASE1_STAGE := "res://data/stages/1/1.json"
const PHASE1_REPLAY := "res://data/replays/1-1.json"
