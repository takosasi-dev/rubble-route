# 全部の区域を通しで遊ぶ確かめ: bot が並びの全部の面とボスを通る(面ごとに、その面で出るはずの物が出る)・同じ入力の列を 2 回流して snapshot と grid_dump が同じ(INV-1)・
# 1-1 の記録(data/replays/1-1.json)を 2 回流して同じ(AC-4)・記録が全部、今の core と面で古くなっていない(流すと出口に着く)・ui の TileMapLayer が events(と巻き戻しの
# grid_dump)だけでマス目と同じになる(INV-2)・面の並び(data/stages/areas.json)とフォルダの面が合い、区域 1〜4 に面が 5 とボスが 1(AC-11)。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const K := preload("res://tests/stage_kit.gd")
const World := preload("res://core/world.gd")
const StageStore := preload("res://core/stage_store.gd")
const StageView := preload("res://ui/stage_view.gd")
const Bot := preload("res://tests/bot.gd")

# 面ごとに bot の通しで出るはずの物(events の種類、敵は 種類/倒し方)
const EXPECT := {
	"1-1": ["chunk_fall", "crush", "walker/crush", "checkpoint", "respawn", "gem"],
	"1-2": ["chunk_fall", "explode", "glass", "gem", "checkpoint"],
	"1-3": ["digger/smash", "gem", "checkpoint"],
	"1-4": ["shot", "turret/fall", "armored/crush", "throw", "bomber/smash", "checkpoint"],
	"1-5": ["crush", "armored/crush", "bomber/smash", "digger/smash", "checkpoint"],
	"1-B": ["boss_bump", "boss_hit", "refill", "boss_1/crush"],
	"2-1": ["chunk_fall", "multi_crush", "walker/crush", "explode", "checkpoint", "respawn"],
	"2-2": ["chunk_fall", "explode", "throw", "bomber/smash", "gem"],
	"2-3": ["walker/smash", "checkpoint"],
	"2-4": ["armored/crush", "digger/smash", "turret/fall", "shot", "gem"],
	"2-5": ["chunk_fall", "explode", "throw", "bomber/smash", "digger/smash"],
	"2-B": ["boss_leap", "boss_bump", "boss_hit", "refill", "boss_2/crush"],
	"3-1": ["chunk_fall", "multi_crush", "walker/crush", "armored/crush", "checkpoint"],
	"3-2": ["digger/smash", "gem", "checkpoint"],
	"3-3": ["armored/crush", "turret/fall", "shot", "checkpoint"],
	"3-4": ["turret/fall", "digger/smash", "explode", "gem"],
	"3-5": ["armored/crush", "digger/smash", "bomber/smash", "throw", "gem"],
	"3-B": ["boss_dive", "boss_emerge", "boss_hit", "refill", "boss_3/crush"],
	"4-1": ["chunk_fall", "multi_crush", "walker/crush", "explode", "gem"],
	"4-2": ["armored/crush", "explode", "throw", "glass"],
	"4-3": ["armored/crush", "turret/fall", "shot"],
	"4-4": ["turret/fall", "bomber/smash", "throw", "explode"],
	"4-5": ["armored/crush", "bomber/smash", "chunk_fall"],
	"4-B": ["boss_bump", "boss_hit", "refill", "boss_4/crush"],
}


func _stages() -> Array:
	var out: Array = []
	for a: Dictionary in StageStore.areas():
		out.append_array(a["stages"])
	return out


func _recorded(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


## 記録を流す。view があれば events を写す。返す物: {world, events}
func _replay(path: String, view: StageView = null) -> Dictionary:
	var doc := _recorded(path)
	var w := World.new(StageStore.load_stage(doc["stage"])["stage"], int(doc["seed"]))
	if view != null:
		view.load_dump(w.grid_dump())
	var log: Array = []
	for inp: Dictionary in World.decode_inputs(doc["inputs"]):
		w.step(inp)
		for e: Dictionary in w.events():
			e["tick"] = w.tick
			log.append(e)
			if view != null:
				if e["type"] == "respawn":
					view.load_dump(w.grid_dump())  # ui と同じ: 巻き戻しは全部を写し直す
				view.apply(e)
	return {"world": w, "events": log}


func _play(s: Dictionary) -> Dictionary:
	var w := World.new(StageStore.load_stage(s["path"])["stage"], 1)
	var res := Bot.play_boss(w, 120 * 180) if s["boss"] else Bot.play(w, 120 * 180)
	res["world"] = w
	return res


func test_areas_list_matches_stage_files() -> bool:
	var listed := {}
	var areas := StageStore.areas()
	eq(areas.map(func(a: Dictionary) -> int: return a["id"]), [1, 2, 3, 4], "区域は 1〜4(AC-11)")
	for a: Dictionary in areas:
		eq(a["stages"].size(), 6, "区域 %d は 5 面とボス(AC-11)" % a["id"])
		ok(a["stages"][-1]["boss"], "区域の最後はボス")
		for i in a["stages"].size():
			var s: Dictionary = a["stages"][i]
			eq(s["id"], "%d-%s" % [a["id"], "B" if s["boss"] else str(i + 1)], "面の名前は区域-番号")
			listed[s["path"]] = true
			ok(StageStore.load_stage(s["path"])["ok"], "読める: %s" % s["path"])
			ok(FileAccess.get_file_as_string(s["path"].get_basename() + ".png.import").contains('importer="keep"'),
				"%s の png は exe にそのまま入る(importer=keep)" % s["id"])
	for dir: String in DirAccess.get_directories_at("res://data/stages"):
		for f: String in DirAccess.get_files_at("res://data/stages".path_join(dir)):
			if f.ends_with(".json"):
				ok(listed.has("res://data/stages".path_join(dir).path_join(f)), "並びに無い面: %s/%s" % [dir, f])
	return true


func test_bot_clears_every_stage() -> bool:
	for s: Dictionary in _stages():
		var res := _play(s)
		var w: World = res["world"]
		eq(w.state(), "clear", "bot が %s の出口に着く" % s["id"])
		var ev: Array = res["events"]
		var seen := {}
		for e: Dictionary in ev:
			seen[e["type"]] = true
			if e["type"] == "enemy_down":
				seen[e["kind"] + "/" + e["by"]] = true
			if e["type"] == "tile_broken" and e["mat"] == 4:
				seen["glass"] = true
		for k: String in EXPECT.get(s["id"], []):
			ok(seen.has(k), "%s で %s が出る" % [s["id"], k])
		ok(EXPECT.has(s["id"]), "%s で出るはずの物を EXPECT に書く" % s["id"])
		var cl := K.of_type(ev, "stage_clear")
		ok(cl.size() == 1 and cl[0]["grade"] in ["S", "A", "B"], "%s で評価が出る" % s["id"])
	return true


func test_same_inputs_same_result_every_stage_inv1() -> bool:
	for s: Dictionary in _stages():
		var res := _play(s)
		var a := World.new(StageStore.load_stage(s["path"])["stage"], 1)
		var b := World.new(StageStore.load_stage(s["path"])["stage"], 1)
		for inp: Dictionary in res["inputs"]:
			a.step(inp)
			a.events()
			b.step(inp)
			b.events()
		ok(a.snapshot() == b.snapshot() and a.grid_dump() == b.grid_dump(), "%s: 同じ入力の列で同じ snapshot と grid_dump(INV-1)" % s["id"])
		ok(a.snapshot() == (res["world"] as World).snapshot(), "%s: bot が遊んだ時と同じ" % s["id"])
	return true


func test_recorded_replay_is_deterministic_ac4() -> bool:
	var a := _replay(B.SMOKE_REPLAY_DIR.path_join("1-1.json"))
	var b := _replay(B.SMOKE_REPLAY_DIR.path_join("1-1.json"))
	var wa: World = a["world"]
	var wb: World = b["world"]
	eq(wa.state(), "clear", "記録を流すと出口に着く(記録が古いなら tests/make_replay.gd で作り直す)")
	ok(wa.snapshot() == wb.snapshot(), "2 回流して最後の snapshot が同じ(AC-4・INV-1)")
	ok(wa.grid_dump() == wb.grid_dump(), "2 回流して grid_dump が同じ(AC-4)")
	eq(JSON.stringify(a["events"]), JSON.stringify(b["events"]), "events の列も同じ")
	ok(K.of_type(a["events"], "crush").size() >= 1, "記録でも区間 3 の walker を潰す")
	eq(K.of_type(a["events"], "respawn").size(), 1, "記録にも restart の巻き戻しが入っている")
	return true


func test_every_smoke_replay_is_fresh() -> bool:
	# smoke が流す記録(各区域の最初の面とボス)が、今の core と面で出口に着く(古ければ python tools/gd.py run res://tests/make_replay.gd)
	for id: String in B.SMOKE_STAGES:
		var path := B.SMOKE_REPLAY_DIR.path_join(id + ".json")
		ok(FileAccess.file_exists(path), "記録がある: %s" % path)
		if FileAccess.file_exists(path):
			eq((_replay(path)["world"] as World).state(), "clear", "%s の記録を流すと出口に着く" % id)
	return true


func test_stage_view_mirrors_grid_inv2() -> bool:
	var view: StageView = StageView.new()
	var res := _replay(B.SMOKE_REPLAY_DIR.path_join("1-1.json"), view)
	var w: World = res["world"]
	var bad := 0
	for y in w.grid.h:
		for x in w.grid.w:
			if view.shown_mat(Vector2i(x, y)) != w.grid.mat(x, y):
				bad += 1
	eq(bad, 0, "TileMapLayer は events だけでマス目と同じ(INV-2)")
	view.free()
	return true
