# 敵 6 種(仕様書 §9.9)を tick の単位で確かめる: この並びでこう動き、こう倒せる。撃つ・投げるの前には必ず予兆(TELEGRAPH)がある。
# walker の 2 回・潰れるは test_world.gd。ここは digger・bat・turret・armored・bomber と、予兆の最短。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const K := preload("res://tests/stage_kit.gd")
const Grid := preload("res://core/grid.gd")
const World := preload("res://core/world.gd")

const HALL := [
	"######################",
	"#....................#",
	"#....................#",
	"#....................#",
	"#....................#",
	"#....................#",
	"#....................#",
	"######################",
]
# 塊を落とす形(test_world の DROP と同じ): 金属の柱の根元 (9, 2) を壊すと、x 9〜12 が床へ落ちる
const DROP := [
	"################",
	"#.......M......#",
	"#.......MDDDD..#",
	"#..............#",
	"#..............#",
	"#..............#",
	"#..............#",
	"#..............#",
	"#..............#",
	"################",
]


func _downs(ev: Array, by: String) -> Array:
	return K.of_type(ev, "enemy_down").filter(func(e: Dictionary) -> bool: return e["by"] == by)


func test_digger_digs_dirt_toward_player() -> bool:
	var rows := K.patch(HALL, {Vector2i(8, 6): "D", Vector2i(8, 5): "M"})
	var w := K.world(rows, Vector2i(3, 6), Vector2i(19, 6), [{"kind": "digger", "cell": [12, 6]}])
	var ev := K.idle(w, 500)
	var broken := K.of_type(ev, "tile_broken")
	eq(broken.size(), 1, "前の土を 1 マス掘る")
	if broken.size() == 1:
		eq([broken[0]["x"], broken[0]["y"]], [8, 6], "掘ったのは自分との間の土")
	eq(K.of_type(ev, "smash").size(), 0, "自分は叩いていない")
	ok(w.enemies.size() == 1 and w.enemies[0].pos.x < 8.5 * B.TILE_PX, "掘った所へ進んで近づく")
	return true


func test_digger_only_digs_dirt_and_can_cut_support() -> bool:
	var w := K.world(K.patch(HALL, {Vector2i(8, 6): "B", Vector2i(8, 5): "M"}), Vector2i(3, 6), Vector2i(19, 6), [{"kind": "digger", "cell": [12, 6]}])
	eq(K.of_type(K.idle(w, 500), "tile_broken").size(), 0, "れんがは掘らない(土だけ)")
	# 上に土が載った土を掘ると、上の土の支えが切れて揺れる(§9.9「掘った所で支えが切れることがある」)
	w = K.world(K.patch(HALL, {Vector2i(8, 6): "D", Vector2i(8, 5): "D"}), Vector2i(3, 6), Vector2i(19, 6), [{"kind": "digger", "cell": [12, 6]}])
	var ev := K.idle(w, 500)
	ok(K.of_type(ev, "chunk_warn").size() >= 1, "掘った上の土が揺れる")
	ok(_downs(ev, "crush").size() <= 1, "下に居れば潰れることもある")
	return true


func test_digger_one_smash() -> bool:
	var w := K.world(HALL, Vector2i(4, 6), Vector2i(19, 6), [{"kind": "digger", "cell": [5, 6]}])
	var ev := K.smash(w)
	eq(_downs(ev, "smash").size(), 1, "叩いて 1 回で倒れる")
	return true


func test_bat_flies_to_player() -> bool:
	var w := K.world(HALL, Vector2i(3, 6), Vector2i(19, 6), [{"kind": "bat", "cell": [8, 4]}])
	var d0: float = w.enemies[0].pos.distance_to(w.player.pos)
	var ev := K.idle(w, 400)
	ok(K.of_type(ev, "hurt").size() >= 1, "近づいてきて当たる")
	ok(w.enemies[0].pos.distance_to(w.player.pos) < d0, "自分に寄った")
	ok(not w.collides(w.enemies[0].rect()), "マス目に入らない")
	# 遠い時はその場で上下に揺れるだけ
	w = K.world(HALL, Vector2i(2, 6), Vector2i(19, 6), [{"kind": "bat", "cell": [17, 2]}])
	var home: Vector2 = w.enemies[0].pos
	var far := 0.0
	for i in 300:
		w.step(K.in_())
		far = maxf(far, w.enemies[0].pos.distance_to(home))
	ok(far <= B.BAT_BOB_PX + 0.5 and far > 1.0, "遠い時は上下に揺れる: %.1f px" % far)
	return true


func test_bat_one_smash() -> bool:
	var w := K.world(HALL, Vector2i(4, 6), Vector2i(19, 6), [{"kind": "bat", "cell": [5, 6]}])
	eq(_downs(K.smash(w), "smash").size(), 1, "叩いて 1 回で倒れる")
	return true


func _turret_world(px: int) -> World:
	return K.world(K.patch(HALL, {Vector2i(12, 6): "D", Vector2i(12, 5): "D"}), Vector2i(px, 6), Vector2i(19, 6), [{"kind": "turret", "cell": [11, 6], "facing": -1}])


func test_turret_warns_then_shoots() -> bool:
	var w := _turret_world(4)
	var ev := K.idle(w, 400)
	var warn := K.of_type(ev, "enemy_warn")
	var shot := K.of_type(ev, "shot")
	ok(warn.size() >= 2 and shot.size() >= 2, "光ってから撃つを繰り返す: 予兆 %d・弾 %d" % [warn.size(), shot.size()])
	if warn.size() >= 1 and shot.size() >= 1:
		eq(shot[0]["tick"] - warn[0]["tick"], B.TURRET_TELEGRAPH_TICKS, "予兆の長さ")
		ok(shot[1]["tick"] - shot[0]["tick"] >= B.TURRET_COOLDOWN_TICKS, "次まで間を置く")
	var hurt := K.of_type(ev, "hurt")
	ok(hurt.size() >= 1 and hurt[0]["tick"] > shot[0]["tick"], "弾が当たる")
	# 後ろ(撃つ向きの反対)に居れば撃たない
	w = K.world(K.patch(HALL, {Vector2i(5, 6): "D", Vector2i(5, 5): "D"}), Vector2i(10, 6), Vector2i(19, 6), [{"kind": "turret", "cell": [4, 6], "facing": -1}])
	eq(K.of_type(K.idle(w, 300), "enemy_warn").size(), 0, "向きの反対には撃たない")
	return true


func test_turret_cannot_be_smashed_but_falls_with_wall() -> bool:
	var w := _turret_world(10)
	w.player.facing = 1
	w.player.invuln = 100000  # 弾で飛ばされないようにして叩き続ける
	var ev := K.smash(w)
	ev.append_array(K.idle(w, B.SMASH_COOLDOWN_TICKS + 2))
	ev.append_array(K.smash(w, B.CHARGE_TICKS + 2))
	ok(K.of_type(ev, "enemy_block").size() >= 2, "叩いても溜め叩きでも効かない")
	eq(K.of_type(ev, "enemy_down").size(), 0, "倒れない")
	# 付いている壁を壊すと落ちて倒れる
	w = _turret_world(4)
	w.debug_hit(Vector2i(12, 6), false)
	ev = K.idle(w, 60)
	eq(_downs(ev, "fall").size(), 1, "壁を壊すと落ちて倒れる(§9.9)")
	return true


func test_armored_only_falls_to_collapse() -> bool:
	var w := K.world(HALL, Vector2i(4, 6), Vector2i(19, 6), [{"kind": "armored", "cell": [5, 6], "static": true}])
	var ev := K.smash(w)
	for i in 3:
		ev.append_array(K.idle(w, B.SMASH_COOLDOWN_TICKS + 2))
		ev.append_array(K.smash(w, B.CHARGE_TICKS + 2 if i == 2 else 1))
	ok(K.of_type(ev, "enemy_block").size() >= 4, "叩いても溜め叩きでも止められる")
	eq(w.enemies.size(), 1, "叩いても倒れない")
	# 樽の爆発でも倒れない(崩れでしか倒れない)
	w = K.world(HALL, Vector2i(2, 6), Vector2i(19, 6), [{"kind": "armored", "cell": [9, 6], "static": true}], 1, {"barrels": [[10, 6]]})
	w.barrels[0]["fuse"] = 1
	ev = K.idle(w, 5)
	eq(K.of_type(ev, "explode").size(), 1, "隣で樽が爆発した")
	eq(w.enemies.size(), 1, "爆発でも倒れない")
	# 崩れで潰れる
	w = K.world(DROP, Vector2i(2, 8), Vector2i(4, 8), [{"kind": "armored", "cell": [11, 8], "static": true}])
	w.debug_hit(Vector2i(9, 2), false)
	ev = K.idle(w, 300)
	eq(_downs(ev, "crush").size(), 1, "落ちてきた塊で倒れる")
	return true


func test_bomber_warns_throws_and_barrel_breaks_terrain() -> bool:
	var rows := K.patch(HALL, {Vector2i(3, 4): "D", Vector2i(4, 4): "D", Vector2i(3, 3): "M", Vector2i(4, 3): "M"})
	var w := K.world(rows, Vector2i(4, 6), Vector2i(19, 6), [{"kind": "bomber", "cell": [9, 6]}])
	var ev := K.idle(w, 300)
	var warn := K.of_type(ev, "enemy_warn")
	var throw := K.of_type(ev, "throw")
	ok(warn.size() >= 1 and throw.size() >= 1, "振りかぶってから投げる")
	if warn.size() >= 1 and throw.size() >= 1:
		eq(throw[0]["tick"] - warn[0]["tick"], B.BOMBER_TELEGRAPH_TICKS, "予兆の長さ")
	var boom := K.of_type(ev, "explode")
	ok(boom.size() >= 1 and boom[0]["tick"] > throw[0]["tick"], "投げた樽が爆発する")
	ok(K.of_type(ev, "hurt").size() >= 1, "自分に当たる")
	ok(K.of_type(ev, "tile_broken").size() >= 1, "投げた樽は地形を壊す(§9.9)")
	eq(K.of_type(ev, "smash").size(), 0, "自分は叩いていない")
	return true


func test_bomber_one_smash() -> bool:
	var w := K.world(HALL, Vector2i(4, 6), Vector2i(19, 6), [{"kind": "bomber", "cell": [5, 6]}])
	eq(_downs(K.smash(w), "smash").size(), 1, "叩いて 1 回で倒れる")
	return true


func test_telegraph_minimum_on_every_attack() -> bool:
	# turret 2・bomber 2 の前を、叩きながら行き来する(ヒットストップも挟む)。どの弾・樽の前にも、同じ敵の予兆が最短の長さ以上前にある
	var rows: Array = []
	for y in 8:
		rows.append("#".repeat(32) if y == 0 or y == 7 else ("#" + ("D" if y == 1 else ".").repeat(30) + "#"))  # 天井の土を時々叩いてヒットストップを挟む
	rows = K.patch(rows, {Vector2i(1, 6): "M", Vector2i(27, 5): "M"})
	var enemies := [{"kind": "turret", "cell": [2, 6], "facing": 1}, {"kind": "turret", "cell": [26, 5], "facing": -1},
		{"kind": "bomber", "cell": [10, 6]}, {"kind": "bomber", "cell": [18, 6]}]
	var w := K.world(rows, Vector2i(6, 6), Vector2i(29, 6), enemies)
	var log: Array = []
	for i in 3000:
		var x := 1 if (i / 300) % 2 == 0 else -1
		if i % 50 == 0:
			w.debug_hit(Vector2i(2 + (i / 50) % 26, 1), false)
		w.step(K.in_(x))
		w.player.hp = B.PLAYER_HP  # 倒れないようにして長く見る
		for e: Dictionary in w.events():
			e["tick"] = w.tick
			log.append(e)
	var tells := {"turret": B.TURRET_TELEGRAPH_TICKS, "bomber": B.BOMBER_TELEGRAPH_TICKS}
	var last_warn := {}
	var attacks := 0
	var kind_of := {}
	for e: Dictionary in log:
		if e["type"] == "enemy_warn":
			last_warn[e["enemy"]] = e["tick"]
			kind_of[e["enemy"]] = e["kind"]
		elif e["type"] == "shot" or e["type"] == "throw":
			attacks += 1
			var id: int = e["enemy"]
			if not last_warn.has(id):
				errors.append("敵 %d が予兆なしに %s" % [id, e["type"]])
			elif e["tick"] - last_warn[id] < tells[kind_of[id]]:
				errors.append("敵 %d の予兆が短い: %d tick" % [id, e["tick"] - last_warn[id]])
			last_warn.erase(id)
	ok(attacks >= 8, "撃つ・投げるが十分に起きた: %d" % attacks)
	ok(K.of_type(log, "smash").any(func(e: Dictionary) -> bool: return e["hit"]), "ヒットストップも挟んだ")
	return true


func test_telegraph_restarts_after_respawn() -> bool:
	# turret が光っている間に旗に触れ、やり直す。戻った後の最初の弾の前にも、戻った後の予兆が最短の長さ以上ある
	var w := K.world(K.patch(HALL, {Vector2i(12, 6): "D", Vector2i(12, 5): "D"}), Vector2i(3, 6), Vector2i(19, 6),
		[{"kind": "turret", "cell": [11, 6], "facing": -1}], 1, {"checkpoints": [[4, 6]]})
	var ev := K.run(w, 12, K.in_(1))
	ok(K.of_type(ev, "checkpoint").size() == 1 and w.enemies[0].tell > 0, "予兆の途中で旗に触れた")
	ev = K.run(w, B.RESTART_HOLD_TICKS, {"x": 0, "up": false, "down": false, "jump": false, "smash": false, "restart": true})
	var rs := K.of_type(ev, "respawn")
	eq(rs.size(), 1, "戻った")
	ev.append_array(K.idle(w, 200))
	var after := ev.filter(func(e: Dictionary) -> bool: return rs.size() == 1 and e["tick"] >= rs[0]["tick"])
	var warn := K.of_type(after, "enemy_warn")
	var shot := K.of_type(after, "shot")
	ok(shot.size() >= 1 and warn.size() >= 1, "戻った後も撃つ")
	if shot.size() >= 1 and warn.size() >= 1:
		ok(warn[0]["tick"] < shot[0]["tick"] and shot[0]["tick"] - warn[0]["tick"] >= B.TURRET_TELEGRAPH_TICKS, "戻った後の最初の弾の前に予兆")
	return true
