# Phase 2 の物を tick の単位で確かめる: ガラスの割れ広がり(FR-5・§10)と着地で割れる(FR-10)・樽(FR-6・§10)・宝石(D-11・FR-14・§10)・
# チェックポイントと地形の巻き戻し(FR-15)・評価(§9.10)・出口の検査 §9.8 の 2・面の json の検査(§9.7)。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const K := preload("res://tests/stage_kit.gd")
const Grid := preload("res://core/grid.gd")
const World := preload("res://core/world.gd")
const Grade := preload("res://core/grade.gd")
const Reach := preload("res://core/reach_check.gd")
const StageStore := preload("res://core/stage_store.gd")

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


func _broken_at(ev: Array) -> Dictionary:
	var out := {}  # Vector2i → tick
	for e: Dictionary in K.of_type(ev, "tile_broken"):
		out[Vector2i(e["x"], e["y"])] = e["tick"]
	return out


# --- ガラス ---

func test_glass_spreads_one_step_per_interval() -> bool:
	var rows := K.patch(HALL, {Vector2i(2, 4): "M", Vector2i(10, 4): "M"})
	for x in range(3, 10):
		rows = K.patch(rows, {Vector2i(x, 4): "G"})
	var w := K.world(rows, Vector2i(2, 6), Vector2i(19, 6))
	w.debug_hit(Vector2i(3, 4), false)
	var at := _broken_at(K.idle(w, 100))
	eq(at.size(), 7, "つながったガラスが全部割れる")
	for x in range(4, 10):
		if at.has(Vector2i(x, 4)) and at.has(Vector2i(x - 1, 4)):
			var gap: int = at[Vector2i(x, 4)] - at[Vector2i(x - 1, 4)]
			eq(gap, B.GLASS_SPREAD_TICKS + (B.HITSTOP_SMASH if x == 4 else 0), "x=%d は 1 つ前から GLASS_SPREAD_TICKS 後(ヒットストップの間は数えない)" % x)
	eq(w.grid.mat(2, 4), Grid.METAL, "金属は残る")
	return true


func test_glass_breaks_one_ring_per_tick_group() -> bool:
	var rows := HALL.duplicate()
	for y in range(4, 7):
		for x in range(4, 7):
			rows = K.patch(rows, {Vector2i(x, y): "G"})
	var w := K.world(rows, Vector2i(2, 6), Vector2i(19, 6))
	w.debug_hit(Vector2i(5, 5), false)
	var at := _broken_at(K.idle(w, 100))
	var t0: int = at.get(Vector2i(5, 5), -1)
	var ring1 := [Vector2i(5, 4), Vector2i(4, 5), Vector2i(6, 5), Vector2i(5, 6)]
	var ring2 := [Vector2i(4, 4), Vector2i(6, 4), Vector2i(4, 6), Vector2i(6, 6)]
	for c: Vector2i in ring1:
		eq(at.get(c, -1), t0 + B.HITSTOP_SMASH + B.GLASS_SPREAD_TICKS, "隣の 4 つは同じ tick(1 段)%s" % c)
	for c: Vector2i in ring2:
		eq(at.get(c, -1), t0 + B.HITSTOP_SMASH + 2 * B.GLASS_SPREAD_TICKS, "角は次の段 %s" % c)
	return true


func test_landing_breaks_glass_below_and_chunk_warns_again() -> bool:
	var rows := [
		"##############",
		"#............#",
		"#.M..........#",
		"#.MDDDD......#",
		"#.M..........#",
		"#.M..........#",
		"#.MGGGGGGG...#",
		"#............#",
		"##############",
	]
	var w := K.world(rows, Vector2i(1, 7), Vector2i(11, 7))
	w.debug_hit(Vector2i(3, 3), false)
	var ev := K.idle(w, 400)
	var lands := K.of_type(ev, "chunk_land")
	var warns := K.of_type(ev, "chunk_warn")
	var falls := K.of_type(ev, "chunk_fall")
	eq(lands.size(), 2, "ガラスに着地 → 床に着地")
	var warned := {}
	for e: Dictionary in warns:
		warned[e["id"]] = e["tick"]
	ok(falls.size() >= 2, "ガラスが割れた後、もう一度落ちる")
	for e: Dictionary in falls:
		ok(warned.has(e["id"]) and e["tick"] - warned[e["id"]] >= B.COLLAPSE_WARN_TICKS, "落ちる前に揺れる(INV-5): 塊 %d" % e["id"])
	for x in range(3, 10):
		eq(w.grid.mat(x, 6), Grid.EMPTY, "ガラスの床は割れ広がって消えた x=%d" % x)
	for x in range(4, 7):
		eq(w.grid.mat(x, 7), Grid.DIRT, "土は床まで落ちた x=%d" % x)
	eq(w.chunks.landed_unsupported, 0, "着地の後の数え直しは割る前(§10 の不具合に数えない)")
	return true


# --- 樽 ---

func test_barrel_smash_explodes_next_tick_with_radius() -> bool:
	var rows := K.patch(HALL, {Vector2i(7, 6): "D", Vector2i(6, 5): "S", Vector2i(5, 4): "M", Vector2i(9, 6): "D"})
	var w := K.world(rows, Vector2i(4, 6), Vector2i(19, 6), [], 1, {"barrels": [[5, 6]]})
	var ev := K.smash(w)
	ev.append_array(K.idle(w, 5))
	var sm := K.of_type(ev, "smash")
	var boom := K.of_type(ev, "explode")
	eq(boom.size(), 1, "叩くと爆発")
	if sm.size() == 1 and boom.size() == 1:
		eq(boom[0]["tick"], sm[0]["tick"] + 1 + B.HITSTOP_SMASH, "叩いた次の tick(ヒットストップの後)")
	var at := _broken_at(ev)
	ok(at.has(Vector2i(7, 6)), "半径の中の土が壊れる")
	ok(at.has(Vector2i(6, 5)), "石も壊れる(傷 2)")
	ok(not at.has(Vector2i(9, 6)), "半径の外は壊れない")
	eq(w.grid.mat(5, 4), Grid.METAL, "金属は壊れない(INV-3)")
	eq(K.of_type(ev, "hurt").size(), 1, "近くの自分に当たる")
	eq(w.barrels.size(), 0, "樽は消える")
	return true


func test_barrel_chain_next_tick() -> bool:
	var w := K.world(HALL, Vector2i(15, 6), Vector2i(19, 6), [], 1, {"barrels": [[5, 6], [7, 6]]})
	w.barrels[0]["fuse"] = 1
	var boom := K.of_type(K.idle(w, 10), "explode")
	eq(boom.size(), 2, "隣の樽も爆発する")
	if boom.size() == 2:
		eq(boom[1]["tick"] - boom[0]["tick"], 1, "同じ tick に連ねない(次の tick)")
	return true


func test_barrel_hit_by_chunk_and_falls_without_floor() -> bool:
	var w := K.world(DROP, Vector2i(2, 8), Vector2i(4, 8), [], 1, {"barrels": [[11, 8]]})
	w.debug_hit(Vector2i(9, 2), false)
	eq(K.of_type(K.idle(w, 300), "explode").size(), 1, "落ちてきた塊が当たると爆発")
	w = K.world(K.patch(HALL, {Vector2i(5, 6): "D"}), Vector2i(2, 6), Vector2i(19, 6), [], 1, {"barrels": [[5, 5]]})
	w.debug_hit(Vector2i(5, 6), false)
	var ev := K.idle(w, 60)
	eq(K.of_type(ev, "explode").size(), 0, "足場が消えても爆発しない")
	ok(absf(w.barrels[0]["pos"].y - 7.0 * B.TILE_PX) < 0.01, "下へ落ちて床に載る: %s" % w.barrels[0]["pos"])
	return true


# --- 宝石 ---

func test_buried_gem_appears_and_is_taken() -> bool:
	var w := K.world(K.patch(HALL, {Vector2i(5, 6): "D"}), Vector2i(4, 6), Vector2i(19, 6), [], 1,
		{"gems": [{"id": 3, "cell": [5, 6], "buried": true}]})
	eq(w.grid.gem(5, 6), 3, "埋まった宝石はマス目にある")
	eq(w.snapshot()["gems"].size(), 0, "埋まっている間は出ていない")
	var ev := K.smash(w)
	var br := K.of_type(ev, "tile_broken")
	ok(br.size() == 1 and br[0]["gem"] == 3, "壊れたマスから宝石が出る")
	eq(w.snapshot()["gems"].size(), 1, "出た")
	ev = K.run(w, 60, K.in_(1))
	eq(K.of_type(ev, "gem").size(), 1, "触れると拾う")
	eq([w.snapshot()["gems_left"], w.snapshot()["gems_total"]], [0, 1], "残り 0 / 全部 1")
	return true


func test_gem_rides_chunk_and_lands() -> bool:
	var w := K.world(L_SHAPE, Vector2i(12, 7), Vector2i(11, 5), [], 1, {"gems": [{"id": 1, "cell": [5, 3], "buried": true}]})
	w.debug_hit(Vector2i(3, 3), false)
	var ev := K.idle(w, 20)
	var chunk_cells: Array = w.snapshot()["chunks"][0]["cells"]
	ok(chunk_cells.any(func(c: Array) -> bool: return c[4] == 1), "揺れている塊のマスに宝石が入っている")
	ev.append_array(K.idle(w, 200))
	eq(w.grid.gem(5, 5), 1, "宝石は塊と一緒に落ちて、着地したマスに埋まっている(§10)")
	eq(w.grid.gem(5, 3), 0, "元の所には無い")
	return true


func test_gem_in_exit_zone_is_put_before_exit() -> bool:
	var w := K.world(DROP, Vector2i(2, 8), Vector2i(11, 8), [], 1, {"gems": [{"id": 2, "cell": [11, 2], "buried": true}]})
	w.debug_hit(Vector2i(9, 2), false)
	K.idle(w, 300)
	var gems: Array = w.snapshot()["gems"]
	eq(gems.size(), 1, "出口の周りで消えた塊の宝石は残る")
	if gems.size() == 1:
		eq(gems[0]["pos"], (Vector2(10, 8) + Vector2(0.5, 0.5)) * B.TILE_PX, "出口の前に置く(§10)")
	return true


func test_free_gem_under_landing_chunk_is_reburied() -> bool:
	var w := K.world(L_SHAPE, Vector2i(12, 7), Vector2i(11, 5), [], 1, {"gems": [{"id": 4, "cell": [5, 5], "buried": false}]})
	w.debug_hit(Vector2i(3, 3), false)
	K.idle(w, 200)
	eq(w.grid.gem(5, 5), 4, "着地したマスに出ていた宝石は埋め直す")
	eq(w.snapshot()["gems"].size(), 0, "塊の中に取り残さない")
	return true


# --- チェックポイント ---

func _cp_world() -> World:
	var rows := K.patch(HALL, {Vector2i(8, 6): "D", Vector2i(8, 5): "D"})
	return K.world(rows, Vector2i(2, 6), Vector2i(19, 6), [{"kind": "walker", "cell": [14, 6], "static": true}], 1,
		{"checkpoints": [[5, 6]], "gems": [{"id": 1, "cell": [10, 6], "buried": false}]})


func test_checkpoint_restores_terrain_enemies_gems_on_down() -> bool:
	var w := _cp_world()
	var ev := K.run(w, 120, K.in_(1))
	eq(K.of_type(ev, "checkpoint").size(), 1, "触れるとチェックポイント")
	var dump := w.grid_dump()
	w.player.pos = Vector2(10.5, 7) * B.TILE_PX  # 宝石を拾う
	K.idle(w, 2)
	w.debug_hit(Vector2i(8, 6), false)
	K.idle(w, 5)
	w.debug_hit(Vector2i(14, 6), true)  # walker を溜め叩きで倒す
	ev = K.idle(w, 60)
	ok(w.grid_dump() != dump, "地形が変わった")
	eq(w.enemies.size(), 0, "walker を倒した")
	eq(w.snapshot()["gems_left"], 0, "宝石を拾った")
	w.player.hp = 1
	w._hurt(1.0, false)
	eq(w.state(), "play", "体力 0 になるのは step の中")
	ev = K.idle(w, B.DOWN_RESPAWN_TICKS + 5)
	var rs := K.of_type(ev, "respawn")
	eq(rs.size(), 1, "体力 0 から DOWN_RESPAWN_TICKS で戻る")
	eq(w.grid_dump(), dump, "地形はチェックポイントを通った時に戻る(FR-15)")
	eq(w.enemies.size(), 1, "敵も戻る")
	eq(w.snapshot()["gems_left"], 1, "その後に拾った宝石も戻る")
	eq(w.player.hp, B.PLAYER_HP, "体力はいっぱい")
	eq(w.state(), "play", "遊びに戻る")
	ok(absf(w.player.pos.x - 5.5 * B.TILE_PX) < 1.0, "チェックポイントに立つ")
	# 同じチェックポイントから 2 回目も同じ地形
	w.debug_hit(Vector2i(8, 5), false)
	K.idle(w, 100)
	ev = K.run(w, B.RESTART_HOLD_TICKS + 2, {"x": 0, "up": false, "down": false, "jump": false, "smash": false, "restart": true})
	eq(K.of_type(ev, "respawn").size(), 1, "restart の長押しでも戻る")
	eq(w.grid_dump(), dump, "2 回目も同じ地形")
	return true


func test_restart_without_checkpoint_goes_to_start() -> bool:
	var w := _cp_world()
	var dump := w.grid_dump()
	w.debug_hit(Vector2i(8, 6), false)
	K.run(w, 30, K.in_(-1))
	var ev := K.run(w, B.RESTART_HOLD_TICKS, {"x": 0, "up": false, "down": false, "jump": false, "smash": false, "restart": true})
	eq(K.of_type(ev, "respawn").size(), 1, "長押しで戻る")
	eq(w.grid_dump(), dump, "最初の地形")
	eq(w.player.pos, Vector2(2.5, 7) * B.TILE_PX, "スタートに立つ")
	ev = K.run(w, B.RESTART_HOLD_TICKS - 1, {"x": 0, "up": false, "down": false, "jump": false, "smash": false, "restart": true})
	eq(K.of_type(ev, "respawn").size(), 0, "短い押しでは戻らない")
	return true


# --- 評価 ---

func test_grade_rules() -> bool:
	eq(Grade.grade(3, 3, 100.0, 240.0), "S", "全部かつ時間内")
	eq(Grade.grade(3, 3, 300.0, 240.0), "A", "全部でも時間切れは A")
	eq(Grade.grade(2, 4, 10.0, 240.0), "A", "半分以上")
	eq(Grade.grade(1, 4, 10.0, 240.0), "B", "半分より少ない")
	eq(Grade.grade(0, 0, 10.0, 240.0), "S", "宝石の無い面は時間内なら S")
	var w := K.world(HALL, Vector2i(2, 6), Vector2i(6, 6), [], 1, {"grade": {"par_seconds": 100}})
	var ev := K.run(w, 200, K.in_(1))
	var cl := K.of_type(ev, "stage_clear")
	eq(cl.size(), 1, "出口に着く")
	if cl.size() == 1:
		eq([cl[0]["grade"], cl[0]["gems"], cl[0]["gems_total"]], ["S", 0, 0], "評価が events に入る")
		ok(cl[0]["seconds"] > 0.0 and cl[0]["seconds"] < 2.0, "かかった秒")
	return true


# --- 出口の検査(§9.8 の 2)と面の検査 ---

func test_reach_check_2_finds_trap_hole() -> bool:
	var rows := [
		"################",
		"#..............#",
		"#..............#",
		"#..............#",
		"#..............#",
		"#..............#",
		"##.#############",
		"##.#############",
		"##.#############",
		"################",
	]
	var r := StageStore.from_image({"version": 1, "player_start": [4, 5], "exit": [13, 5]}, K.image(rows))
	ok(r["ok"], "読める")
	var st: Dictionary = r["stage"]
	var g := Grid.new(st["w"], st["h"])
	g.data = st["cells"]
	ok(Reach.reachable(g, st["player_start"], st["exit"]), "1 は通る(出口に届く)")
	var e := Reach.escapable(g, st["player_start"], st["exit"])
	ok(not e["ok"], "2 は通らない(落ちて入れるが跳んで出られない穴)")
	eq(e["stuck"], Vector2i(2, 8), "穴の底")
	ok(StageStore.check_reach(st) != "", "load_stage の検査でも落ちる")
	# 穴を 2 段にすれば出られる
	rows[8] = "################"
	st = StageStore.from_image({"version": 1, "player_start": [4, 5], "exit": [13, 5]}, K.image(rows))["stage"]
	eq(StageStore.check_reach(st), "", "2 段の穴は跳んで出られる")
	return true


func test_all_shipped_stages_pass_checks_ac2() -> bool:
	var n := 0
	for dir: String in DirAccess.get_directories_at("res://data/stages"):
		for f: String in DirAccess.get_files_at("res://data/stages".path_join(dir)):
			if f.ends_with(".json"):
				var r := StageStore.load_stage("res://data/stages".path_join(dir).path_join(f))
				ok(r["ok"], "%s/%s: %s" % [dir, f, r["error"]])
				n += 1
	ok(n >= 1, "面がある")
	return true


func test_stage_rules_r2_support_metal_and_counts() -> bool:
	# R-2 で測った 2 点: 400 × 36 の試しの地形で、金属 4% は 1 step の最大 2 ms 以下、金属なしは 6〜8 ms(4 ms を超える)
	const Fuzz := preload("res://tests/fuzz.gd")
	for s in range(1, 4):
		var none := Fuzz.big_stage(s, 0)
		none["enemies"] = []
		none["barrels"] = []
		ok("支え" in StageStore.check_rules(none), "金属なしの大きな面は止める(種 %d、%s 歩)" % [s, StageStore.support_steps(none)["steps"]])
		var four := Fuzz.big_stage(s, 4)
		four["enemies"] = []
		four["barrels"] = []
		eq(StageStore.check_rules(four), "", "金属 4 パーセントの面は通す(種 %d)" % s)
	# 支えにつながらない塊・敵と樽の数・大きさ
	var rows := K.patch(HALL, {Vector2i(8, 6): "D"})
	var st: Dictionary = StageStore.from_image({"version": 1, "player_start": [2, 6], "exit": [19, 6]}, K.image(rows))["stage"]
	eq(StageStore.check_rules(st), "", "床に付いた土は通す")
	st["cells"][(3 * st["w"] + 8) * 2] = Grid.DIRT  # 宙に浮いた土
	ok("支え" in StageStore.check_rules(st), "どこにも付いていない土は止める")
	st["cells"][(3 * st["w"] + 8) * 2] = Grid.EMPTY
	st["enemies"] = range(B.STAGE_MAX_ENEMIES + 1).map(func(i: int) -> Dictionary: return {"kind": "walker", "cell": Vector2i(3, 6)})
	ok("敵" in StageStore.check_rules(st), "敵が多すぎる面は止める")
	st["enemies"] = []
	st["barrels"] = range(B.STAGE_MAX_BARRELS + 1).map(func(i: int) -> Vector2i: return Vector2i(3, 6))
	ok("樽" in StageStore.check_rules(st), "樽が多すぎる面は止める")
	st["barrels"] = []
	st["w"] = B.STAGE_MAX_W + 1
	ok("大きすぎる" in StageStore.check_rules(st), "§4 の 2 より大きい面は止める")
	return true


func test_stage_json_rejects_bad_things() -> bool:
	var base := {"version": 1, "player_start": [2, 6], "exit": [19, 6]}
	var img := K.image(K.patch(HALL, {Vector2i(8, 6): "D", Vector2i(9, 6): "M"}))
	var cases := {
		"知らない敵": {"enemies": [{"kind": "dragon", "cell": [5, 6]}]},
		"turret の壁が無い": {"enemies": [{"kind": "turret", "cell": [5, 6], "facing": 1}]},
		"turret の向き": {"enemies": [{"kind": "turret", "cell": [7, 6], "facing": 0}]},
		"敵が壁の中": {"enemies": [{"kind": "walker", "cell": [8, 6]}]},
		"樽が壁の中": {"barrels": [[8, 6]]},
		"宝石が金属に埋まる": {"gems": [{"id": 1, "cell": [9, 6], "buried": true}]},
		"埋まっていない宝石が壁の中": {"gems": [{"id": 1, "cell": [8, 6]}]},
		"宝石の id が重なる": {"gems": [{"id": 1, "cell": [3, 3]}, {"id": 1, "cell": [4, 3]}]},
		"宝石の id が大きすぎる": {"gems": [{"id": 64, "cell": [3, 3]}]},
		"チェックポイントが壁の中": {"checkpoints": [[8, 6]]},
	}
	for name: String in cases:
		var doc := base.duplicate()
		doc.merge(cases[name])
		ok(not StageStore.from_image(doc, img)["ok"], "読み込まない: %s" % name)
	var good := base.duplicate()
	good.merge({"enemies": [{"kind": "turret", "cell": [7, 6], "facing": -1}], "gems": [{"id": 1, "cell": [8, 6], "buried": true}],
		"barrels": [[4, 6]], "checkpoints": [[5, 6]]})
	var r := StageStore.from_image(good, img)
	ok(r["ok"], "正しい物は読む: %s" % r["error"])
	return true


func test_1_3_hidden_gem_by_up_smash_and_jump() -> bool:
	# 1-3 の宝石 2((23, 11) の土の中。Phase 2 の 1-1 の区間 7 を移した)は、真下から上を叩いて出し、跳んで取る(bot は取らない。S に要る)
	var w := World.new(StageStore.load_stage("res://data/stages/1/3.json")["stage"], 1)
	w.enemies = []  # digger が寄ってこないようにして、宝石だけを見る
	w.player.pos = Vector2(23.5, 14) * B.TILE_PX
	K.idle(w, 5)
	var ev := K.smash(w, 1, true)
	var br := K.of_type(ev, "tile_broken")
	ok(br.size() == 1 and br[0]["gem"] == 2, "上を叩くと宝石 2 が出る: %s" % [br])
	K.idle(w, B.SMASH_COOLDOWN_TICKS)
	ev = K.run(w, 40, K.in_(0, false, false, true))
	eq(K.of_type(ev, "gem").map(func(e: Dictionary) -> int: return e["id"]), [2], "跳ぶと取れる")
	return true
