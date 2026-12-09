# ボス 2〜4(区域 2〜4、担当の案)を tick の単位で確かめる: bot が倒して出口へ(落ちてきた塊でだけ削れる)・攻撃の予兆の最短(跳ぶ・突き上げ・撃つ)・
# 叩く・樽では減らない・ボスが居る間は出口が開かない・やり直すと予兆から出し直す・大石蛙の地面の揺れ(同じ床だけ)・大土竜は地中で当たらない・掘削機は掘り抜き、金属で止まる。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const K := preload("res://tests/stage_kit.gd")
const Grid := preload("res://core/grid.gd")
const World := preload("res://core/world.gd")
const StageStore := preload("res://core/stage_store.gd")
const Bot := preload("res://tests/bot.gd")
const PATHS := {"boss_2": "res://data/stages/2/boss.json", "boss_3": "res://data/stages/3/boss.json", "boss_4": "res://data/stages/4/boss.json"}
# 攻撃の events と、その前の予兆の最短
const ATTACK := {"boss_2": ["boss_leap", B.BOSS2_TELEGRAPH_TICKS], "boss_3": ["boss_emerge", B.BOSS3_TELEGRAPH_TICKS],
	"boss_4": ["shot", B.BOSS4_TELEGRAPH_TICKS]}
# 平らな床の部屋(ボス 4 の撃つ・掘る・止まる、ボス 2 の揺れを見る)
const ROOM := [
	"##############################",
	"#............................#",
	"#............................#",
	"#............................#",
	"#............................#",
	"#............................#",
	"##############################",
]


func _world(kind: String) -> World:
	return World.new(StageStore.load_stage(PATHS[kind])["stage"], 1)


func _boss(w: World) -> RefCounted:
	for e: RefCounted in w.enemies:
		if e.is_boss():
			return e
	return null


## 予兆(enemy_warn)の後、攻撃の events まで kind の最短以上か。返す物: 見た攻撃の数。
func _check_telegraph(ev: Array, kind: String) -> int:
	var last_warn := -100000
	var n := 0
	for e: Dictionary in ev:
		if e["type"] == "enemy_warn":
			last_warn = e["tick"]
		elif e["type"] == ATTACK[kind][0]:
			n += 1
			ok(e["tick"] - last_warn >= ATTACK[kind][1], "%s の %s は予兆の %d tick 以上後(%d)" % [kind, ATTACK[kind][0], ATTACK[kind][1], e["tick"] - last_warn])
	return n


func test_bot_beats_bosses_2_to_4_and_exits() -> bool:
	for kind: String in PATHS:
		var w := _world(kind)
		var res := Bot.play_boss(w, 120 * 180)
		var ev: Array = res["events"]
		eq(w.state(), "clear", "bot が %s を倒して出口に着く" % kind)
		eq(K.of_type(ev, "boss_hit").size(), B.BOSS_HP[kind], "%s は塊が %d 回当たって倒れる" % [kind, B.BOSS_HP[kind]])
		ok(K.of_type(ev, "enemy_down").any(func(e: Dictionary) -> bool: return e["kind"] == kind and e["by"] == "crush"), "%s は崩れで倒れる" % kind)
		ok(K.of_type(ev, "refill").size() >= 1, "%s: 吊り岩が戻る(落とせる塊が尽きない)" % kind)
		if kind != "boss_4":  # ボス 4 は柱の上の自分を撃たない(下の test で見る)
			ok(_check_telegraph(ev, kind) >= 1, "%s の攻撃が出る" % kind)
	return true


func test_smash_and_barrel_do_not_hurt_bosses() -> bool:
	for kind: String in PATHS:
		var w := _world(kind)
		var boss := _boss(w)
		boss.cooldown = 100000
		boss.stun = 100000  # 動かない(ボス 3 は地上のまま)
		w.player.pos = boss.pos + Vector2(-90, 0)
		w.player.facing = 1
		var ev := K.smash(w, 1)
		eq(boss.hp, B.BOSS_HP[kind], "%s は叩いても減らない" % kind)
		ok(K.of_type(ev, "enemy_block").size() == 1, "%s は叩くと弾かれる" % kind)
		w.barrels.append({"id": 99, "pos": boss.pos + Vector2(60, 0), "vel": Vector2.ZERO, "thrown": false, "fuse": 1})
		ev = K.idle(w, 3)
		ok(K.of_type(ev, "explode").size() == 1, "樽が爆発する")
		eq(boss.hp, B.BOSS_HP[kind], "%s は樽でも減らない" % kind)
	return true


func test_exit_closed_and_restart_redoes_telegraph() -> bool:
	for kind: String in PATHS:
		var w := _world(kind)
		var boss := _boss(w)
		w.player.pos = World._feet(w.exit_cell)
		var seen := false
		for i in 1500:
			w.step(K.in_())
			if boss.tell > 0:
				seen = true
				break
		eq(w.state(), "play", "%s が居る間は出口に立っても終わらない" % kind)
		ok(seen, "%s が予兆を出す" % kind)
		var r := {"x": 0, "up": false, "down": false, "jump": false, "smash": false, "restart": true}
		for i in B.RESTART_HOLD_TICKS:
			w.step(r)
		var b2 := _boss(w)
		ok(b2.tell == 0 and not b2.charging, "%s: やり直すと予兆から出し直す" % kind)
		eq(b2.hp, B.BOSS_HP[kind], "%s: 体力は最初に戻る" % kind)
	return true


func test_boss2_lands_short_and_shock_hits_only_same_floor() -> bool:
	# 床の上の自分: 手前に降り(自分の上には降りない)、地面の揺れが当たる
	var w := K.world(ROOM, Vector2i(5, 5), Vector2i(27, 5), [{"kind": "boss_2", "cell": [12, 5]}])
	var boss := _boss(w)
	var ev := K.idle(w, 400)
	var land := K.of_type(ev, "boss_bump")
	ok(land.size() >= 1, "降りる")
	ok(_check_telegraph(ev, "boss_2") >= 1, "かがんでから跳ぶ")
	ok(K.of_type(ev, "hurt").size() >= 1, "同じ床に立っていると、降りた時の揺れが当たる")
	ok(boss.pos.x > w.player.pos.x + B.ENEMY_SIZE["boss_2"].x / 2.0, "自分の手前に降りる(重ならない): 蛙 %.0f 自分 %.0f" % [boss.pos.x, w.player.pos.x])
	# 跳んでいる自分には当たらない: 降りる tick に空中に居れば揺れは届かない
	w = K.world(ROOM, Vector2i(5, 5), Vector2i(27, 5), [{"kind": "boss_2", "cell": [12, 5]}])
	boss = _boss(w)
	var hurt := 0
	for i in 400:
		var air: bool = boss.charging and boss.vy > 0.0  # 蛙が落ち始めたら跳ぶ
		w.step(K.in_(0, false, false, air))
		hurt += K.of_type(w.events(), "hurt").size()
	eq(hurt, 0, "蛙が降りる時に跳んでいれば揺れは当たらない")
	return true


func test_boss3_cannot_be_hit_under_ground_and_emerges_at_player() -> bool:
	var w := K.world(ROOM, Vector2i(8, 5), Vector2i(27, 5), [{"kind": "boss_3", "cell": [20, 5]}])
	var boss := _boss(w)
	var dove := false
	for i in 600:
		w.step(K.in_())
		w.events()
		if boss.under:
			dove = true
			break
	ok(dove, "休んだ後にもぐる")
	w.player.pos = boss.pos + Vector2(-50, 0)
	w.player.facing = 1
	var ev := K.smash(w, 1)
	eq(K.of_type(ev, "enemy_block").size() + K.of_type(ev, "enemy_hit").size(), 0, "地中の土竜は叩けない")
	ev = K.idle(w, 600)
	ok(_check_telegraph(ev, "boss_3") >= 1, "地面が揺れてから突き上げる")
	ok(K.of_type(ev, "hurt").size() >= 1, "立ったままだと突き上げが当たる")
	return true


func test_boss4_drills_brick_stops_at_metal_and_shoots_after_telegraph() -> bool:
	var rows := K.patch(ROOM, {Vector2i(14, 4): "B", Vector2i(14, 5): "B", Vector2i(4, 4): "M", Vector2i(4, 5): "M"})
	var w := K.world(rows, Vector2i(26, 5), Vector2i(27, 5), [{"kind": "boss_4", "cell": [20, 5]}])
	var boss := _boss(w)
	boss.facing = -1
	boss.cooldown = 100000  # 撃たない
	var ev := K.idle(w, 900)
	eq(w.grid.mat(14, 5), Grid.EMPTY, "前の れんが を掘り抜く")
	ok(K.of_type(ev, "tile_broken").size() >= 2, "掘ると壊れる")
	var bump := K.of_type(ev, "boss_bump")
	ok(bump.size() >= 1, "金属にぶつかる")
	eq(w.grid.mat(4, 5), Grid.METAL, "金属は掘れない")
	# 撃つ: 同じ高さに居ると、光ってから左右へ
	w = K.world(ROOM, Vector2i(10, 5), Vector2i(27, 5), [{"kind": "boss_4", "cell": [18, 5]}])
	ev = K.idle(w, 300)
	ok(_check_telegraph(ev, "boss_4") >= 2, "光ってから左右へ撃つ(2 発)")
	return true
