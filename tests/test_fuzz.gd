# でたらめに壊す試験を、区域 1〜4 の全部の面(各 5 面とボス)で種 1〜SEEDS(AC-6・AC-7・AC-8・INV-6)。400 × 36 の 1000 回と面ごとの重さ(R-2・AC-10)は slow_fuzz.gd。
# 時間はここでは見ない。決まりが 1 つでも破れたら、どの面のどの種かを出して落とす。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Fuzz := preload("res://tests/fuzz.gd")
const StageStore := preload("res://core/stage_store.gd")
const HITS := 150
const SEEDS := 20


func test_fuzz_every_stage() -> bool:
	var all: Array = []
	for a: Dictionary in StageStore.areas():
		all.append_array(a["stages"])
	for s: Dictionary in all:
		var stage: Dictionary = StageStore.load_stage(s["path"])["stage"]
		var falls := 0
		var max_flood := 0
		for seed_value in range(1, SEEDS + 1):
			var r := Fuzz.run(stage, seed_value, HITS)
			for e: String in r["errors"]:
				errors.append("%s: %s" % [s["id"], e])
			max_flood = maxi(max_flood, r["max_flood"])
			falls += r["events"].filter(func(e: Dictionary) -> bool: return e["type"] == "chunk_fall").size()
			if errors.size() > 10:
				return true
		print("FUZZ %s 種 1〜%d × %d 回: 塊が落ちた %d 回、1 回の探索の最大 %d マス(上限 %d)" % [s["id"], SEEDS, HITS, falls, max_flood, B.FLOOD_LIMIT])
		ok(falls >= 10, "%s: 試験で塊が落ちている: %d" % [s["id"], falls])
	return true


func test_fuzz_small_big_stage_once() -> bool:
	# 400 × 36 の地形と決まりの確かめだけ(短く)。時間は slow_fuzz で測る
	var r := Fuzz.run(Fuzz.big_stage(1), 1, 100)
	errors.append_array(r["errors"])
	return true
