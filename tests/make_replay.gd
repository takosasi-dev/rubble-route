# bot に --smoke が流す面(balance の SMOKE_STAGES。各区域の最初の面とボス)を遊ばせ、入力の列を data/replays/<面の id>.json に書く
# (--smoke と tests/test_replay.gd が流す)。実行: python tools/gd.py run res://tests/make_replay.gd   全部出口に着けば REPLAY_OK。core や面を変えたら作り直す。
extends SceneTree

const B := preload("res://core/balance.gd")
const World := preload("res://core/world.gd")
const StageStore := preload("res://core/stage_store.gd")
const Bot := preload("res://tests/bot.gd")
const SEED := 1


func _initialize() -> void:
	var code := 0
	var by_id := {}
	for a: Dictionary in StageStore.areas():
		for s: Dictionary in a["stages"]:
			by_id[s["id"]] = s
	for id: String in B.SMOKE_STAGES:
		if not by_id.has(id):
			print("並びに無い面: %s" % id)
			code = 1
			continue
		code = maxi(code, _make(by_id[id]))
	quit(code)


func _make(s: Dictionary) -> int:
	var r := StageStore.load_stage(s["path"])
	if not r["ok"]:
		print(r["error"])
		return 1
	var w := World.new(r["stage"], SEED)
	var res := Bot.play_boss(w, 120 * 180) if s["boss"] else Bot.play(w, 120 * 180)
	print("bot: %s %d tick、状態 %s" % [s["path"], w.tick, w.state()])
	if w.state() != "clear":
		return 1
	var out_path := B.SMOKE_REPLAY_DIR.path_join(s["id"] + ".json")
	var doc := {"version": 1, "stage": s["path"], "seed": SEED, "inputs": World.encode_inputs(res["inputs"])}
	var f := FileAccess.open(ProjectSettings.globalize_path(out_path), FileAccess.WRITE)
	f.store_string(JSON.stringify(doc) + "\n")
	f.close()
	print("REPLAY_OK %s %d 区切り" % [out_path, doc["inputs"].size()])
	return 0
