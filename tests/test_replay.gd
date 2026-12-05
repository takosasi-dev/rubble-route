# 区域 1 を通しで遊ぶ確かめ: bot が 1-1〜1-5 とボスの面を全部通る(面ごとに、その面で教える物が出る)・同じ入力の列を 2 回流して snapshot と grid_dump が同じ(INV-1)・
# 1-1 の記録(data/replays/1-1.json)を 2 回流して同じ(AC-4)で、今の core と面で古くなっていない・ui の TileMapLayer が events(と巻き戻しの grid_dump)だけで
# マス目と同じになる(INV-2)・面の並び(data/stages/areas.json)とフォルダの面が合う。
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
}


func _recorded() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(B.SMOKE_REPLAY))


## 記録を流す。view があれば events を写す。返す物: {world, events}
func _replay(view: StageView = null) -> Dictionary:
	var doc := _recorded()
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
	eq(areas.size(), 1, "区域は 1 つ(区域 2〜4 は Phase 4)")
	for a: Dictionary in areas:
		eq(a["stages"].size(), 6, "区域 %d は 5 面とボス(AC-11 の区域 1)" % a["id"])
		ok(a["stages"][-1]["boss"], "区域の最後はボス")
		for s: Dictionary in a["stages"]:
			listed[s["path"]] = true
			ok(StageStore.load_stage(s["path"])["ok"], "読める: %s" % s["path"])
	for dir: String in DirAccess.get_directories_at("res://data/stages"):
		for f: String in DirAccess.get_files_at("res://data/stages".path_join(dir)):
			if f.ends_with(".json"):
				ok(listed.has("res://data/stages".path_join(dir).path_join(f)), "並びに無い面: %s/%s" % [dir, f])
	return true


func test_bot_clears_every_area1_stage() -> bool:
	for s: Dictionary in StageStore.areas()[0]["stages"]:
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
		for k: String in EXPECT[s["id"]]:
			ok(seen.has(k), "%s で %s が出る" % [s["id"], k])
		var cl := K.of_type(ev, "stage_clear")
		ok(cl.size() == 1 and cl[0]["grade"] in ["S", "A", "B"], "%s で評価が出る" % s["id"])
	return true


func test_same_inputs_same_result_every_stage_inv1() -> bool:
	for s: Dictionary in StageStore.areas()[0]["stages"]:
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
	var a := _replay()
	var b := _replay()
	var wa: World = a["world"]
	var wb: World = b["world"]
	eq(wa.state(), "clear", "記録を流すと出口に着く(記録が古いなら tests/make_replay.gd で作り直す)")
	ok(wa.snapshot() == wb.snapshot(), "2 回流して最後の snapshot が同じ(AC-4・INV-1)")
	ok(wa.grid_dump() == wb.grid_dump(), "2 回流して grid_dump が同じ(AC-4)")
	eq(JSON.stringify(a["events"]), JSON.stringify(b["events"]), "events の列も同じ")
	ok(K.of_type(a["events"], "crush").size() >= 1, "記録でも区間 3 の walker を潰す")
	eq(K.of_type(a["events"], "respawn").size(), 1, "記録にも restart の巻き戻しが入っている")
	return true


func test_stage_view_mirrors_grid_inv2() -> bool:
	var view: StageView = StageView.new()
	var res := _replay(view)
	var w: World = res["world"]
	var bad := 0
	for y in w.grid.h:
		for x in w.grid.w:
			if view.shown_mat(Vector2i(x, y)) != w.grid.mat(x, y):
				bad += 1
	eq(bad, 0, "TileMapLayer は events だけでマス目と同じ(INV-2)")
	view.free()
	return true
