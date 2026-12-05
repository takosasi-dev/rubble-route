# 1-1 を通しで遊ぶ確かめ: bot が出口に着く・記録した入力の列(data/replays/1-1.json)を 2 回流して最後の snapshot と grid_dump が同じ(AC-4・INV-1)・
# 記録が今の core と面で古くなっていない(区間 2・3 で塊が落ち、敵を潰し、出口に着く)・ui の TileMapLayer が events だけでマス目と同じになる(INV-2)。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const K := preload("res://tests/stage_kit.gd")
const World := preload("res://core/world.gd")
const StageStore := preload("res://core/stage_store.gd")
const StageView := preload("res://ui/stage_view.gd")
const Bot := preload("res://tests/bot.gd")


func _world(seed_value: int = 1) -> World:
	return World.new(StageStore.load_stage(B.PHASE1_STAGE)["stage"], seed_value)


func _recorded() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(B.PHASE1_REPLAY))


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
				view.apply(e)
	return {"world": w, "events": log}


func test_bot_clears_1_1() -> bool:
	var w := _world()
	var res := Bot.play(w, 120 * 180)
	eq(w.state(), "clear", "bot が出口に着く")
	var ev: Array = res["events"]
	ok(K.of_type(ev, "chunk_fall").size() >= 2, "区間 2・3 で塊が落ちる")
	eq(K.of_type(ev, "crush").size(), 1, "区間 3 の walker を塊で潰す")
	ok(K.of_type(ev, "smash").any(func(e: Dictionary) -> bool: return e["charged"]), "区間 4 で溜め叩き")
	eq(K.of_type(ev, "hurt").size(), 0, "bot は当たらない")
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
	eq(K.of_type(a["events"], "crush").size(), 1, "記録でも walker を潰す")
	eq(K.of_type(a["events"], "chunk_land").size(), 2, "記録でも区間 2・3 の塊が着地する")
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
