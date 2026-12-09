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

# --- 面の作りの決まり(R-2 の判断「面の作りで避ける」、2026-12-05。stage_store.check_rules と tools/check_stages.gd が止める) ---
const STAGE_MAX_W := 400  # 面の大きさの上限(仕様書 §4 の 2)
const STAGE_MAX_H := 36
const STAGE_MAX_ENEMIES := 24  # 1 面に置ける敵の数(ボスも 1 と数える)
const STAGE_MAX_BARRELS := 12  # 1 面に置ける樽の数(bomber が投げる樽は数えない)
const SUPPORT_MAX_STEPS := 26  # どの壊せるマスからも、壊せるマスを伝ってこの歩数以内に金属か岩盤がある(金属の無い大きな面を作らない)。
# 26 は Phase 2 の測りから: 400 × 36 の試しの地形で、金属 4% は 20〜26 歩で 1 step の最大 2 ms 以下、金属なしは 48〜52 歩で 6〜8 ms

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

# --- 敵(仮。Phase 2 で 6 種。仕様書 §9.9 に数の無い物は全部 仮) ---
const WALKER_W := 32.0
const WALKER_H := 36.0
const WALKER_SPEED := 50.0
const WALKER_HP := 2  # 叩いて 2 回(§9.9)
# 当たりの箱(幅, 高さ px)。足元の真ん中が位置。絵からは作らない(共通 §3)
const ENEMY_SIZE := {
	"walker": Vector2(32, 36), "digger": Vector2(32, 30), "bat": Vector2(30, 22),
	"turret": Vector2(30, 30), "armored": Vector2(34, 36), "bomber": Vector2(30, 40),
	"boss_1": Vector2(118, 76),  # 3 マス弱 × 2 マス弱。吊り岩(下の端が床から 2 マス上)の下をくぐれる高さ
	"boss_2": Vector2(110, 64), "boss_3": Vector2(110, 60), "boss_4": Vector2(118, 64),  # どれも吊り岩(3 マス)の下に収まる幅
}
# 叩いて倒れるまでの回数(溜め叩きは 2 回分)。無い種類は叩いても倒れない(turret は叩けない、armored は崩れでしか倒れない §9.9)
const ENEMY_HP := {"walker": WALKER_HP, "digger": 1, "bat": 1, "bomber": 1}
const ARMORED_SPEED := 40.0
const DIGGER_SPEED := 45.0
const DIGGER_SENSE_CELLS := 10  # 自分がこの列の数より近く、上下 DIGGER_SENSE_ROWS 段の中に居ると近づく
const DIGGER_SENSE_ROWS := 2
const DIG_TICKS := 30  # 前の土 1 マスを掘るのにかかる長さ(土だけ掘る)
const BAT_SPEED := 90.0
const BAT_SENSE_CELLS := 7  # これより近いと自分の胸へ飛んでくる。遠い時はその場で上下に揺れる
const BAT_BOB_PX := 6.0
const BAT_BOB_TICKS := 120
const TURRET_RANGE_CELLS := 12  # 向きの側のこの列の数の中、上下 TURRET_RANGE_ROWS 段の中に自分が居ると撃つ
const TURRET_RANGE_ROWS := 1
const TURRET_TELEGRAPH_TICKS := 48  # 撃つ前に光る長さ(予兆。0.4 秒)
const TURRET_COOLDOWN_TICKS := 150
const SHOT_SPEED := 320.0
const SHOT_R := 6.0  # 弾の当たりの半径
const SHOT_MAX_TICKS := 600
const BOMBER_RANGE_CELLS := 10
const BOMBER_TELEGRAPH_TICKS := 60  # 投げる前に振りかぶる長さ(予兆。0.5 秒)
const BOMBER_COOLDOWN_TICKS := 200
const BOMBER_THROW_VY := 700.0  # 投げる上向きの速さ。横の速さは、同じ高さに戻るまでに自分の所へ届くように決める
const BOMBER_THROW_MAX_VX := 500.0

# --- ボス 1(区域 1。担当の案、2026-12-05。仕様書 §9.9「崩れを当てて削る」。依頼者が後で変えられるように値はここ) ---
const BOSS1_HP := 3  # 落ちてきた塊が 1 回当たるごとに 1 減る(叩く・樽では減らない)
const BOSS1_WALK_SPEED := 45.0
const BOSS1_RANGE_CELLS := 16  # 自分がこの列の数より近く、上下 BOSS1_RANGE_ROWS 段の中に居ると突進の予兆を出す
const BOSS1_RANGE_ROWS := 3
const BOSS1_TELEGRAPH_TICKS := 72  # 突進の前に光る長さ(予兆。0.6 秒)
const BOSS1_CHARGE_SPEED := 420.0
const BOSS1_STUN_TICKS := 240  # 壁・柱にぶつかってふらつく長さ(2 秒)。この間に吊り岩を落とす
const BOSS1_COOLDOWN_TICKS := 60  # ふらつきが明けてから、次の予兆までの最短

# --- ボス 2〜4(区域 2〜4。担当の案、2026-12-09。どれも落ちてきた塊でだけ削れる。値は全部 仮) ---
# ボス 2「大石蛙」(区域 2): かがんで(予兆)から、自分の手前を目がけて跳び、降りた時に地面を揺らす(同じ床に立っている自分に当たる)。降りたら休む
const BOSS2_HP := 3
const BOSS2_RANGE_CELLS := 20
const BOSS2_RANGE_ROWS := 4  # 柱の上の自分も見る
const BOSS2_TELEGRAPH_TICKS := 72  # かがむ長さ(予兆。0.6 秒)
const BOSS2_JUMP_VY := 700.0  # 跳ぶ上向きの速さ(頂点は約 2 マス。吊り岩の下の端より低い)
const BOSS2_JUMP_MAX_VX := 600.0
const BOSS2_LAND_GAP_PX := 30.0  # 自分の手前のこれだけ離れた所に降りる(自分の上には降りない)
const BOSS2_REST_TICKS := 240  # 降りてから休む長さ(2 秒)。この間に吊り岩を落とす
const BOSS2_COOLDOWN_TICKS := 60
const BOSS2_SHOCK_CELLS := 4  # 降りた時の地面の揺れが届く列の数(同じ床に立っている時だけ。跳ぶか柱に乗ればよける)
# ボス 3「大土竜」(区域 3): 地上で休む → もぐって自分の足元へ → 地面が揺れて(予兆)から突き上げる
const BOSS3_HP := 3
const BOSS3_TELEGRAPH_TICKS := 72  # 地面が揺れる長さ(予兆。0.6 秒)
const BOSS3_DIG_SPEED := 150.0  # 地中を進む速さ(px/s。走るより遅い)
const BOSS3_UNDER_MIN_TICKS := 90  # もぐってから、出るまでの最短
const BOSS3_REST_TICKS := 240  # 出てから地上で休む長さ(2 秒)
const BOSS3_EMERGE_SEARCH_CELLS := 6  # 足元が地形でふさがっていれば、左右にこのマス数まで出られる所を探す
# ボス 4「鉄の掘削機」(区域 4): 床を往復して壊せるマスを掘り抜き、金属・岩盤にぶつかると少し止まる。同じ高さに居ると、光って(予兆)から左右へ撃つ
const BOSS4_HP := 4
const BOSS4_SPEED := 140.0
const BOSS4_STUN_TICKS := 96  # ぶつかって止まる長さ(0.8 秒。ボス 1〜3 より短い = 来るのを読んで先に導火線を割る)
const BOSS4_TELEGRAPH_TICKS := 60  # 撃つ前に光る長さ(予兆。0.5 秒)
const BOSS4_RANGE_CELLS := 14
const BOSS4_RANGE_ROWS := 1
const BOSS4_COOLDOWN_TICKS := 240
const BOSS4_DRILL_DAMAGE := 2  # 前の壊せるマスに 1 回で入れる傷(溜め叩きと同じ。石も壊れる)
const BOSS_HP := {"boss_1": BOSS1_HP, "boss_2": BOSS2_HP, "boss_3": BOSS3_HP, "boss_4": BOSS4_HP}

# --- 樽(FR-6。仮) ---
const BARREL_RADIUS_CELLS := 2  # 爆発の半径(マス。§9.11)
const BARREL_W := 30.0
const BARREL_H := 34.0
const BARREL_DAMAGE := 2  # 半径の中のマスに傷 2(金属と岩盤は除く。石も壊れる)

# --- ガラス・宝石・チェックポイント・やり直し ---
const GLASS_SPREAD_TICKS := 4  # ガラスが割れ広がる間隔(§9.11)。1 回に 1 段(§10)
const GEM_BOX := 24.0  # 宝石を拾う箱(px)
const RESTART_HOLD_TICKS := 72  # restart の長押し(0.6 秒)で最後のチェックポイントから
const DOWN_RESPAWN_TICKS := 180  # 体力 0 から最後のチェックポイントに戻るまで(1.5 秒)

# --- 画面(ui が読む。仮) ---
const SHAKE_MAX := 10.0  # 着地の揺れの上限(px)
const SHAKE_CHARGED := 3.0  # 溜め叩きが当たった時の揺れ
const SHAKE_EXPLODE := 7.0  # 樽の爆発の揺れ(Phase 2)
const SHAKE_MS := 260
const SHAKE_SCALE := 1.0  # 揺れの強さ。0 で揺らさない(起動引数 --shake=0 / 0.5 / 1 で変えられる)
const FLASH_ON := true  # 白い光(起動引数 --flash=0 で切る)
const FLASH_MS := 70
const WARN_JITTER_PX := 2.0  # 揺れている塊の震え
const DEBRIS_PER_TILE := 6
const DEBRIS_LIFETIME := 0.7
const SFX_DB := -6.0
const BGM_DB := -15.0  # BGM(区域ごとに 1 曲、Phase 4)は効果音の下に置く。仮
const LAND_DB_PER_CELL := 0.3  # 着地の音を塊の大きさで大きくする(上限 LAND_DB_MAX)
const LAND_DB_MAX := 6.0
const CHECKPOINT_NOTE_MS := 1200  # 旗に触れた時の「チェックポイント」の文字を出しておく長さ
const MULTI_NOTE_MS := 1200  # まとめ(崩れ 1 回で 2 体以上、D-9)の文字を出しておく長さ。点の 2 倍は作らない(2026-12-09 の決定)
const SMOKE_STEPS_PER_FRAME := 2000  # --smoke は時計を待たずに進める
const SMOKE_BOSS_STEPS_PER_FRAME := 30  # ボスの面は 1 フレームずつ描く(絵の道を通す)
# --- 画面・保存・設定(Phase 3) ---
const SAVE_PATH := "user://save.json"
const SMOKE_SAVE_PATH := "user://smoke_save.json"  # --smoke は本物の保存に書かない(最初に消す)
const VOLUME_STEPS := [0.0, 0.25, 0.5, 0.75, 1.0]  # 音量の段(主の出口の大きさ)
const DEFAULT_VOLUME := 3
const SHAKE_STEPS := [0.0, 0.5, 1.0]  # 揺れ: なし・半分・普通(共通 §4)
const DEFAULT_SHAKE := 2
const REMAP_ACTIONS := ["move_left", "move_right", "aim_up", "aim_down", "jump", "smash", "restart"]  # キーを変えられる動作(一時停止は Esc のまま)
const CLEAR_WAIT_MS := 1500  # 出口に着いてから結果の画面に移るまで
const FADE_MS := 200
const RESULT_INPUT_DELAY_MS := 600  # 結果の画面が出てから、ボタンを受けるまで(跳ぶの連打で押さない)
const SMOKE_STAGE := "res://data/stages/1/1.json"
const SMOKE_REPLAY := "res://data/replays/1-1.json"
const SMOKE_REPLAY_DIR := "res://data/replays"  # <面の id>.json(bot の記録。tests/make_replay.gd が作る)
# --smoke が順に遊ぶ面(各区域の最初の面とボス。区域 1 → 2 → 3 → 4 の解放と保存を通す)
const SMOKE_STAGES := ["1-1", "1-B", "2-1", "2-B", "3-1", "3-B", "4-1", "4-B"]
