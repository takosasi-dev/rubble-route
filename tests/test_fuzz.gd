# でたらめに壊す試験を 1-1 で種 1〜100(AC-6・AC-7・AC-8・INV-6)。400 × 36 の 1000 回(R-2・AC-10)は slow_fuzz.gd。
# 時間はここでは見ない(1-1 は小さい)。決まりが 1 つでも破れたら、どの種かを出して落とす。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Fuzz := preload("res://tests/fuzz.gd")
const StageStore := preload("res://core/stage_store.gd")
const HITS := 150


func test_fuzz_1_1_seeds_1_to_100() -> bool:
	var stage: Dictionary = StageStore.load_stage(B.PHASE1_STAGE)["stage"]
	var falls := 0
	var max_flood := 0
	for s in range(1, 101):
		var r := Fuzz.run(stage, s, HITS)
		errors.append_array(r["errors"])
		max_flood = maxi(max_flood, r["max_flood"])
		falls += r["events"].filter(func(e: Dictionary) -> bool: return e["type"] == "chunk_fall").size()
		if errors.size() > 10:
			break
	print("FUZZ 1-1 種 1〜100 × %d 回: 塊が落ちた %d 回、1 回の探索の最大 %d マス(上限 %d)" % [HITS, falls, max_flood, B.FLOOD_LIMIT])
	ok(falls > 100, "試験で塊が十分に落ちている: %d" % falls)
	return true


func test_fuzz_small_big_stage_once() -> bool:
	# 400 × 36 の地形と決まりの確かめだけ(短く)。時間は slow_fuzz で測る
	var r := Fuzz.run(Fuzz.big_stage(1), 1, 100)
	errors.append_array(r["errors"])
	return true
