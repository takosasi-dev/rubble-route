# core の決まりを tick の単位で確かめる: 材料と傷(INV-3)・跳ぶ高さと段・前を叩く行・溜め叩きの境・ヒットストップと入力の貯め・
# 支えと揺れと着地(AC-5・INV-5)・揺れている塊を叩く(FR-8)・出口の周り(AC-9)・潰す・当たる・揺れている塊への着地(§10)。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const K := preload("res://tests/stage_kit.gd")
const Grid := preload("res://core/grid.gd")
const StageStore := preload("res://core/stage_store.gd")
const Reach := preload("res://core/reach_check.gd")

const ROOM := [
	"################",
	"#..............#",
	"#..............#",
	"#..............#",
	"#..............#",
	"#..............#",
	"#..............#",
	"################",
]
# AC-5: 金属だけの L 字に、土の張り出し(行 3 の x 3〜7。根元は x 3)
const L_SHAPE := [
	"##############",
	"#............#",
	"#.M..........#",
	"#.MDDDDD.....#",
	"#.M..........#",
	"#.M..........#",
	"#.MMMMMMMMM..#",
	"#............#",
	"##############",
]


func _room(patch: Dictionary) -> Array:
	var rows := ROOM.duplicate()
	for p: Vector2i in patch:
		var r: String = rows[p.y]
		rows[p.y] = r.substr(0, p.x) + patch[p] + r.substr(p.x + 1)
	return rows


func test_stage_1_1_loads_and_reaches_exit() -> bool:
	var r := StageStore.load_stage(B.SMOKE_STAGE)
	ok(r["ok"], "1-1 を読めない: %s" % r["error"])
	if not r["ok"]:
		return true
	var st: Dictionary = r["stage"]
	eq([st["w"], st["h"]], [128, 18], "1-1 の大きさ(区間 1〜4 と出口。Phase 2 の区間 5〜11 は 1-2〜1-5 へ移した)")
	var g := Grid.new(st["w"], st["h"])
	g.data = st["cells"]
	ok(Reach.reachable(g, st["player_start"], st["exit"]), "§9.8 の 1: 壊せるマスを空にした 1-1 で出口に届く")
	return true


func test_stage_rejects_unknown_color_and_blocked_exit() -> bool:
	var img := K.image(ROOM)
	img.set_pixel(5, 5, Color(0.1, 0.9, 0.1))
	var r := StageStore.from_image({"version": 1, "player_start": [2, 6], "exit": [13, 6]}, img)
	ok(not r["ok"] and "色" in r["error"], "知らない色は読み込まない")
	r = StageStore.from_image({"version": 1, "player_start": [2, 6], "exit": [13, 6]}, K.image(_room({Vector2i(12, 4): "D"})))
	ok(not r["ok"] and "出口" in r["error"], "出口の周りに土があれば読み込まない")
	r = StageStore.from_image({"version": 1, "player_start": [2, 6], "exit": [30, 6]}, K.image(ROOM))
	ok(not r["ok"], "出口が地形の外")
	return true


func test_materials_and_inv3() -> bool:
	var g := Grid.new(7, 1)
	for m in 7:
		g.set_cell(m, 0, m)
	eq(g.hit(1, 0, 1, false), Grid.BROKEN, "土は 1 で壊れる")
	eq(g.hit(2, 0, 1, false), Grid.DAMAGED, "れんがは 1 では傷だけ")
	eq(g.hit(2, 0, 1, false), Grid.BROKEN, "れんがは 2 で壊れる")
	eq(g.hit(3, 0, 1, false), Grid.NO_EFFECT, "石は叩くでは傷にならない")
	eq(g.damage(3, 0), 0, "石の傷は増えない")
	eq(g.hit(3, 0, 2, true), Grid.BROKEN, "石は溜め叩きの 2 で壊れる")
	eq(g.hit(4, 0, 1, false), Grid.BROKEN, "ガラスは 1")
	for m: int in [5, 6]:
		for i in 5:
			eq(g.hit(m, 0, 2, true), Grid.NO_EFFECT, "金属・岩盤は壊れない(INV-3)")
		eq(g.mat(m, 0), m, "金属・岩盤が残る")
	eq(g.mat(-1, 0), Grid.BEDROCK, "外は岩盤")
	return true


func test_jump_height_depends_on_hold() -> bool:
	var rise := []
	for hold: int in [200, 1]:
		var w := K.world(ROOM, Vector2i(5, 6), Vector2i(13, 6))
		K.idle(w, 5)
		var y0 := w.player.pos.y
		var top := y0
		for i in 120:
			w.step(K.in_(0, false, false, i < hold))
			top = minf(top, w.player.pos.y)
		rise.append(y0 - top)
	ok(rise[0] > B.JUMP_CELLS * B.TILE_PX and rise[0] < (B.JUMP_CELLS + 1) * B.TILE_PX, "長押しで 2 マスは越え 3 マスは越えない: %.1f px" % rise[0])
	ok(rise[1] < rise[0] * 0.5, "短く押すと低い: %.1f px" % rise[1])
	return true


func test_step_up_one_cell_only() -> bool:
	var w := K.world(_room({Vector2i(6, 6): "M"}), Vector2i(3, 6), Vector2i(13, 6))
	for i in 120:
		w.step(K.in_(1))
	ok(w.player.pos.x > 7 * B.TILE_PX, "1 マスの段は登って越える: x=%.1f" % w.player.pos.x)
	w = K.world(_room({Vector2i(6, 6): "M", Vector2i(6, 5): "M"}), Vector2i(3, 6), Vector2i(13, 6))
	for i in 120:
		w.step(K.in_(1))
	ok(w.player.pos.x < 6 * B.TILE_PX, "2 マスの壁は歩いて越えない: x=%.1f" % w.player.pos.x)
	return true


func test_front_smash_hits_upper_row_first() -> bool:
	var w := K.world(_room({Vector2i(5, 5): "D", Vector2i(5, 6): "D"}), Vector2i(4, 6), Vector2i(13, 6))
	K.idle(w, 5)
	var ev := K.smash(w)
	var broken := K.of_type(ev, "tile_broken")
	eq(broken.size(), 1, "叩くで 1 マス")
	if broken.size() == 1:
		eq([broken[0]["x"], broken[0]["y"]], [5, 5], "体の上の行を先に")
	K.idle(w, B.SMASH_COOLDOWN_TICKS + 5)
	broken = K.of_type(K.smash(w), "tile_broken")
	if broken.size() == 1:
		eq([broken[0]["x"], broken[0]["y"]], [5, 6], "上が空なら足元の行")
	else:
		errors.append("2 回目の叩くで壊れない")
	return true


func test_charge_threshold() -> bool:
	for n: int in [B.CHARGE_TICKS, B.CHARGE_TICKS + 1]:
		var w := K.world(_room({Vector2i(5, 5): "S", Vector2i(5, 6): "S"}), Vector2i(4, 6), Vector2i(13, 6))
		K.idle(w, 5)
		var ev := K.smash(w, n)
		var sm := K.of_type(ev, "smash")
		eq(sm.size(), 1, "離した時に 1 回叩く")
		var charged := n > B.CHARGE_TICKS
		if sm.size() == 1:
			eq(sm[0]["charged"], charged, "%d tick 押して離した" % n)
		eq(K.of_type(ev, "tile_broken").size(), 2 if charged else 0, "石は溜め叩き(3×3)でだけ壊れる(%d tick)" % n)
		eq(w.hitstop_left, B.HITSTOP_CHARGED if charged else 0, "当たらなければヒットストップ無し")
	return true


func test_down_smash_in_air_and_up_smash() -> bool:
	var w := K.world(_room({Vector2i(5, 3): "D"}), Vector2i(5, 6), Vector2i(13, 6))
	K.idle(w, 5)
	var ev := K.smash(w, 1, true)
	eq(K.of_type(ev, "tile_broken").size(), 0, "上の上は届かない(体の上の 1 マスだけ)")
	w = K.world(_room({Vector2i(5, 4): "D"}), Vector2i(5, 6), Vector2i(13, 6))
	K.idle(w, 5)
	ev = K.smash(w, 1, true)
	eq(K.of_type(ev, "tile_broken").size(), 1, "上を叩く")
	# 下: 床の 1 段上に土を置き、跳んで空中で下を叩く
	w = K.world(_room({Vector2i(5, 6): "D"}), Vector2i(5, 5), Vector2i(13, 6))
	K.idle(w, 5)
	for i in 2:
		w.step(K.in_(0, false, false, true))
	ok(not w.player.grounded, "跳んでいる")
	w.step(K.in_(0, false, true, true, true))
	w.step(K.in_(0, false, true, true, false))
	ev = w.events()
	ok(not w.player.grounded, "空中のまま叩いた")
	eq(K.of_type(ev, "tile_broken").size(), 1, "空中で下を叩く")
	return true


func test_hitstop_buffers_jump() -> bool:
	var w := K.world(_room({Vector2i(9, 6): "D"}), Vector2i(5, 6), Vector2i(13, 6))
	K.idle(w, 5)
	w.debug_hit(Vector2i(9, 6), false)
	w.step(K.in_())
	eq(w.hitstop_left, B.HITSTOP_SMASH, "叩いて当たったらヒットストップ")
	var y := w.player.pos.y
	w.step(K.in_(0, false, false, true))  # 止まっている間に押す
	eq(w.player.pos.y, y, "止まっている間は動かない")
	w.step(K.in_(0, false, false, true))
	w.step(K.in_(0, false, false, true))
	ok(w.player.vel.y < 0.0, "止まっている間の押しは貯めて、明けてから跳ぶ")
	return true


func test_ac5_overhang_warns_falls_lands() -> bool:
	var w := K.world(L_SHAPE, Vector2i(12, 7), Vector2i(11, 5))
	w.debug_hit(Vector2i(3, 3), false)
	var log: Array = []
	for i in 200:
		w.step(K.in_())
		for e: Dictionary in w.events():
			e["tick"] = w.tick
			log.append(e)
	var warn := K.of_type(log, "chunk_warn")
	var fall := K.of_type(log, "chunk_fall")
	var land := K.of_type(log, "chunk_land")
	eq([warn.size(), fall.size(), land.size()], [1, 1, 1], "warn・fall・land が 1 回ずつ")
	if warn.size() == 1 and fall.size() == 1 and land.size() == 1:
		eq(warn[0]["size"], 4, "張り出しの 4 マス")
		eq(fall[0]["tick"] - warn[0]["tick"], B.COLLAPSE_WARN_TICKS + B.HITSTOP_SMASH, "揺れは COLLAPSE_WARN_TICKS(ヒットストップの間は数えない)")
		ok(land[0]["tick"] > fall[0]["tick"], "落ちてから着地")
	for x in range(4, 8):
		eq(w.grid.mat(x, 5), Grid.DIRT, "床(金属の上)に戻った x=%d" % x)
		eq(w.grid.mat(x, 3), Grid.EMPTY, "元の所は空 x=%d" % x)
	eq(w.chunks.list.size(), 0, "塊は残らない")
	eq(w.chunks.landed_unsupported, 0, "着地の後に支えなしにならない(§10)")
	return true


func test_warn_counts_ticks_without_hitstop_charged() -> bool:
	var w := K.world(L_SHAPE, Vector2i(12, 7), Vector2i(11, 5))
	w.debug_hit(Vector2i(3, 4), true)  # 3×3 で根元(3,3)を含む。溜めはヒットストップ 6
	var log: Array = []
	for i in 200:
		w.step(K.in_())
		for e: Dictionary in w.events():
			e["tick"] = w.tick
			log.append(e)
	var warn := K.of_type(log, "chunk_warn")
	var fall := K.of_type(log, "chunk_fall")
	if warn.size() == 1 and fall.size() == 1:
		eq(fall[0]["tick"] - warn[0]["tick"], B.COLLAPSE_WARN_TICKS + B.HITSTOP_CHARGED, "溜め叩きの後の揺れ")
	else:
		errors.append("warn %d・fall %d" % [warn.size(), fall.size()])
	return true


func test_hitting_warn_chunk_recounts_with_new_ids() -> bool:
	var w := K.world(L_SHAPE, Vector2i(12, 7), Vector2i(11, 5))
	w.debug_hit(Vector2i(3, 3), false)
	var ev := K.idle(w, 10)
	eq(K.of_type(ev, "chunk_warn").size(), 1, "揺れ始めた")
	w.debug_hit(Vector2i(5, 3), false)  # 揺れている塊の真ん中
	ev = K.idle(w, 1)
	var warns := K.of_type(ev, "chunk_warn")
	eq(warns.map(func(e: Dictionary) -> int: return e["id"]), [2, 3], "戻して数え直し、2 つの塊が新しい id で揺れる")
	eq(warns.map(func(e: Dictionary) -> int: return e["size"]), [1, 2], "塊の大きさ")
	ev = K.idle(w, 200)
	eq(K.of_type(ev, "chunk_fall").map(func(e: Dictionary) -> int: return e["id"]), [2, 3], "1 は落ちず、2・3 が落ちる")
	return true


func test_brick_in_warn_chunk_keeps_damage() -> bool:
	var rows := L_SHAPE.duplicate()
	rows[3] = "#.MDBBDD.....#"
	var w := K.world(rows, Vector2i(12, 7), Vector2i(11, 5))
	w.debug_hit(Vector2i(3, 3), false)
	K.idle(w, 5)
	w.debug_hit(Vector2i(4, 3), false)  # れんがに傷 1。壊れないので塊のまま
	var ev := K.idle(w, 300)
	eq(K.of_type(ev, "chunk_warn").size(), 0, "傷だけなら数え直さない")
	eq([w.grid.mat(4, 5), w.grid.damage(4, 5)], [Grid.BRICK, 1], "傷は着地の後も残る")
	return true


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


func test_ac9_exit_zone_stays_empty() -> bool:
	var w := K.world(DROP, Vector2i(2, 8), Vector2i(11, 8))
	w.debug_hit(Vector2i(9, 2), false)  # 根元。x 10〜12 が出口の周り(x 10〜12、行 5〜8)へ落ちる
	var ev := K.idle(w, 300)
	var z: Rect2i = w.zone
	for y in range(z.position.y, z.end.y):
		for x in range(z.position.x, z.end.x):
			eq(w.grid.mat(x, y), Grid.EMPTY, "出口の周り (%d, %d) が空(INV-6)" % [x, y])
	eq(K.of_type(ev, "tile_broken").size(), 1 + 3, "根元 1 と、出口の周りで消えた 3 マス")
	eq(w.chunks.list.size(), 0, "消えきった塊は残らない")
	return true


func test_crush_and_multi_crush() -> bool:
	var w := K.world(DROP, Vector2i(2, 8), Vector2i(4, 8), [{"kind": "walker", "cell": [11, 8]}, {"kind": "walker", "cell": [12, 8]}])
	w.debug_hit(Vector2i(9, 2), false)
	var ev := K.idle(w, 300)
	eq(K.of_type(ev, "crush").size(), 2, "2 体とも潰れる(D-8)")
	var mc := K.of_type(ev, "multi_crush")
	eq(mc.size(), 1, "まとめ(D-9)")
	if mc.size() == 1:
		eq(mc[0]["count"], 2, "まとめの数")
	eq(w.enemies.size(), 0, "敵は残らない")
	return true


func test_walker_two_hits() -> bool:
	var w := K.world(ROOM, Vector2i(4, 6), Vector2i(13, 6), [{"kind": "walker", "cell": [5, 6]}])
	w.enemies[0].facing = 1
	var ev := K.smash(w)
	eq(K.of_type(ev, "enemy_hit").size(), 1, "叩いて当たる")
	eq(w.enemies.size(), 1, "1 回では倒れない")
	K.idle(w, B.SMASH_COOLDOWN_TICKS)
	w.player.pos.x = w.enemies[0].pos.x - 40.0
	w.player.facing = 1
	ev = K.smash(w)
	eq(w.enemies.size(), 0, "2 回で倒れる(§9.9)")
	return true


func test_chunk_hurts_player_and_pushes_out() -> bool:
	var w := K.world(DROP, Vector2i(11, 8), Vector2i(4, 8))
	K.idle(w, 5)
	w.debug_hit(Vector2i(9, 2), false)
	var ev := K.idle(w, 300)
	var hurt := K.of_type(ev, "hurt")
	eq(hurt.size(), 1, "落ちてきた塊で 1 回だけ当たる")
	eq(w.player.hp, B.PLAYER_HP - 1, "体力 −1")
	var r := w.player.rect()
	ok(r.position.x >= 13 * B.TILE_PX - 0.01 or r.end.x <= 10 * B.TILE_PX + 0.01, "塊の外へ押し出された: %s" % r)
	ok(not w.collides(r), "押し出された所は空いている")
	return true


const STACK := [
	"################",
	"#.M............#",
	"#.MDDDDDD......#",
	"#.M............#",
	"#.M............#",
	"#.MDDDDDD......#",
	"#..............#",
	"#..............#",
	"#..............#",
	"################",
]


func test_lands_on_warn_chunk_and_falls_together() -> bool:
	var w := K.world(STACK, Vector2i(10, 8), Vector2i(13, 8))
	w.debug_hit(Vector2i(3, 2), false)  # 上の張り出し(x 4〜8)
	var log: Array = []
	for i in 400:
		if i == 40:
			w.debug_hit(Vector2i(3, 5), false)  # 下の張り出しを揺らす
		w.step(K.in_())
		for e: Dictionary in w.events():
			e["tick"] = w.tick
			log.append(e)
	var lands := K.of_type(log, "chunk_land")
	var falls := K.of_type(log, "chunk_fall")
	eq(lands.size(), 2, "上が揺れている塊に着地 → まとめて落ちて床に着地")
	eq(falls.size(), 2, "落ちたのは 2 回(上と、まとめた下)")
	if lands.size() == 2 and falls.size() == 2:
		eq(lands[0]["id"], 1, "先に上が着地")
		ok(lands[0]["tick"] < falls[1]["tick"], "下が揺れている間に着地した")
		eq(lands[1]["size"], 10, "下はまとめて 10 マスで着地")
	for x in range(4, 9):
		eq([w.grid.mat(x, 7), w.grid.mat(x, 8)], [Grid.DIRT, Grid.DIRT], "2 段に積もった x=%d" % x)
	eq(w.chunks.landed_unsupported, 0, "着地の後に支えなしにならない")
	return true


func test_support_flood_limit_d3() -> bool:
	# 宙に浮いた土の塊。30 × 30 = 900 マスは上限 600 を超えるので「支えあり」、20 × 20 = 400 マスは支えなしの塊になる
	const Support := preload("res://core/support.gd")
	for n: int in [30, 20]:
		var g := Grid.new(40, 40)
		for y in range(5, 5 + n):
			for x in range(5, 5 + n):
				g.set_cell(x, y, Grid.DIRT)
		var sp := Support.new()
		var found := sp.find_unsupported(g, [Vector2i(5, 5), Vector2i(6, 5)])
		if n == 30:
			eq(found.size(), 0, "上限を超える塊は支えありとして扱う(D-3)")
			eq(sp.max_visited, B.FLOOD_LIMIT, "探索は上限ちょうどで止まる(INV-4)")
		else:
			eq(found.size(), 1, "上限より小さい浮いた塊は 1 つ")
			if found.size() == 1:
				eq(found[0].size(), n * n, "塊の大きさ")
	return true


func test_tap_during_cooldown_is_kept() -> bool:
	var w := K.world(_room({Vector2i(5, 5): "D", Vector2i(5, 6): "D"}), Vector2i(4, 6), Vector2i(13, 6))
	K.idle(w, 5)
	var ev := K.smash(w)
	ev.append_array(K.smash(w))  # 叩いてすぐ(smash_cd の間)にもう 1 回
	ev.append_array(K.idle(w, B.SMASH_COOLDOWN_TICKS + 10))
	eq(K.of_type(ev, "smash").size(), 2, "連打の 2 回目も、明けてから叩く")
	eq(K.of_type(ev, "tile_broken").size(), 2, "2 マス壊れる")
	return true


func test_riding_a_falling_chunk_does_not_hurt() -> bool:
	# §10: 自分が立っている塊が崩れる → 一緒に落ちる。着地で体力は減らない
	var w := K.world(L_SHAPE, Vector2i(5, 2), Vector2i(11, 5))
	K.idle(w, 10)
	eq(w.player.pos.y, 3.0 * B.TILE_PX, "張り出しの上に立っている")
	w.debug_hit(Vector2i(3, 3), false)
	var ev := K.idle(w, 200)
	eq(K.of_type(ev, "chunk_land").size(), 1, "塊は着地した")
	eq(K.of_type(ev, "hurt").size(), 0, "乗っていた自分は当たらない")
	eq(w.player.pos.y, 5.0 * B.TILE_PX, "塊と一緒に下りて、着地した塊の上に立つ")
	return true


func test_chunk_safe_columns_push_without_damage() -> bool:
	# Phase 2 の決定: 区間 2 では塊に当たっても体力が減らない(面の json の chunk_safe_x)。押し出しはする
	var w := K.world(DROP, Vector2i(11, 8), Vector2i(4, 8), [], 1, {"chunk_safe_x": [[9, 13]]})
	K.idle(w, 5)
	w.debug_hit(Vector2i(9, 2), false)
	var ev := K.idle(w, 300)
	eq(K.of_type(ev, "hurt").size(), 0, "chunk_safe_x の列では hurt が出ない")
	eq(w.player.hp, B.PLAYER_HP, "体力はそのまま")
	ok(not w.collides(w.player.rect()), "押し出されて塊に埋まっていない")
	return true


func test_static_walker_stays() -> bool:
	var w := K.world(ROOM, Vector2i(2, 6), Vector2i(13, 6), [{"kind": "walker", "cell": [8, 6], "static": true}])
	var x0: float = w.enemies[0].pos.x
	K.idle(w, 300)
	eq(w.enemies[0].pos.x, x0, "static の walker は動かない(1-1 の区間 3、仕様書 §1)")
	var r := StageStore.from_image({"version": 1, "player_start": [2, 6], "exit": [13, 6],
		"enemies": [{"kind": "walker", "cell": [8, 6], "static": "yes"}]}, K.image(ROOM))
	ok(not r["ok"], "static が真偽でなければ読み込まない")
	return true


func test_stage_1_1_section2_safe_and_section3_static() -> bool:
	var st: Dictionary = StageStore.load_stage(B.SMOKE_STAGE)["stage"]
	var safe: Array = st["chunk_safe_x"]
	ok(safe.size() == 1 and safe[0].x <= 37 and safe[0].y >= 45, "区間 2(列 37〜45)が chunk_safe_x に入る: %s" % [safe])
	var walkers: Array = st["enemies"].filter(func(e: Dictionary) -> bool: return e["kind"] == "walker")
	ok(walkers.size() == 1 and walkers[0]["static"] and walkers[0]["cell"].x < 80, "区間 3 の walker は static")
	return true
