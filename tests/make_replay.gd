# bot に 1-1 を遊ばせ、入力の列を data/replays/1-1.json に書く(--smoke と tests/test_replay.gd が流す)。
# 実行: python tools/gd.py run res://tests/make_replay.gd   出口に着けば REPLAY_OK。core や面を変えたら作り直す。
extends SceneTree

const B := preload("res://core/balance.gd")
const World := preload("res://core/world.gd")
const StageStore := preload("res://core/stage_store.gd")
const Bot := preload("res://tests/bot.gd")
const SEED := 1


func _initialize() -> void:
	var r := StageStore.load_stage(B.PHASE1_STAGE)
	if not r["ok"]:
		print(r["error"])
		quit(1)
		return
	var w := World.new(r["stage"], SEED)
	var res := Bot.play(w, 120 * 180)
	print("bot: %d tick、状態 %s" % [w.tick, w.state()])
	if w.state() != "clear":
		quit(1)
		return
	var doc := {"version": 1, "stage": B.PHASE1_STAGE, "seed": SEED, "inputs": World.encode_inputs(res["inputs"])}
	var f := FileAccess.open(ProjectSettings.globalize_path(B.PHASE1_REPLAY), FileAccess.WRITE)
	f.store_string(JSON.stringify(doc) + "\n")
	f.close()
	print("REPLAY_OK %d 区切り" % doc["inputs"].size())
	quit(0)
