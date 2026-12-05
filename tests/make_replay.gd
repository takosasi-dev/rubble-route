# bot に 1-1 とボスの面を遊ばせ、入力の列を data/replays/1-1.json・1-B.json に書く(--smoke と tests/test_replay.gd が流す)。
# 実行: python tools/gd.py run res://tests/make_replay.gd   出口に着けば REPLAY_OK。core や面を変えたら作り直す。
extends SceneTree

const B := preload("res://core/balance.gd")
const World := preload("res://core/world.gd")
const StageStore := preload("res://core/stage_store.gd")
const Bot := preload("res://tests/bot.gd")
const SEED := 1


func _initialize() -> void:
	var code := 0
	for job: Array in [[B.SMOKE_STAGE, B.SMOKE_REPLAY, false], [B.SMOKE_BOSS_STAGE, B.SMOKE_BOSS_REPLAY, true]]:
		code = maxi(code, _make(job[0], job[1], job[2]))
	quit(code)


func _make(stage_path: String, out_path: String, boss: bool) -> int:
	var r := StageStore.load_stage(stage_path)
	if not r["ok"]:
		print(r["error"])
		return 1
	var w := World.new(r["stage"], SEED)
	var res := Bot.play_boss(w, 120 * 180) if boss else Bot.play(w, 120 * 180)
	print("bot: %s %d tick、状態 %s" % [stage_path, w.tick, w.state()])
	if w.state() != "clear":
		return 1
	var doc := {"version": 1, "stage": stage_path, "seed": SEED, "inputs": World.encode_inputs(res["inputs"])}
	var f := FileAccess.open(ProjectSettings.globalize_path(out_path), FileAccess.WRITE)
	f.store_string(JSON.stringify(doc) + "
")
	f.close()
	print("REPLAY_OK %s %d 区切り" % [out_path, doc["inputs"].size()])
	return 0
