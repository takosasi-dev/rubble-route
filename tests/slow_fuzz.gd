# R-2・AC-10: 400 × 36 の地形(Phase 2 から敵と樽とガラスの割れ広がり込み)と、同梱の全部の面(Phase 3。敵・樽・ボス込み)で、
# でたらめに 1000 回壊し、叩いた tick の world.step() の時間の中央値と最大を出す。同じ種は毎回同じ step になるので、各種を 3 回流して
# step ごとの最小を取り(同じ PC の他の物による揺れを除く)、その最大を出す。生の最大も出す。時間で落とさない。決まり(INV-3〜6・AC-7・AC-8)は落とす。
# 実行: python tools/gd.py test slow_fuzz(名前を渡した時だけ回る)
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Fuzz := preload("res://tests/fuzz.gd")
const StageStore := preload("res://core/stage_store.gd")
const RUNS := 3
const ROOT := "res://data/stages"


## make は種から面を作る Callable。返す物: 3 回の最小の最大(µs)。
func _measure(label: String, seed_value: int, make: Callable) -> int:
	var best := PackedInt64Array()
	var raw_max := 0
	var r: Dictionary
	var st: Dictionary
	for k in RUNS:
		st = make.call(seed_value)
		r = Fuzz.run(st, seed_value, 1000)
		if k == 0:
			errors.append_array(r["errors"])
			best = r["step_us"].duplicate()
		else:
			for i in best.size():
				best[i] = mini(best[i], r["step_us"][i])
		raw_max = maxi(raw_max, Fuzz.median_max(r["step_us"])[1])
	var mm := Fuzz.median_max(best)
	var falls: int = r["events"].filter(func(e: Dictionary) -> bool: return e["type"] == "chunk_fall").size()
	print("R2 %s 種 %d(%d × %d、敵 %d・樽 %d、支えまで最大 %d 歩): 1 step 中央 %d us、最大 %.2f ms(3 回の最小)/ 生の最大 %.2f ms、塊が落ちた %d 回、探索の最大 %d マス"
		% [label, seed_value, st["w"], st["h"], st["enemies"].size(), st["barrels"].size(), StageStore.support_steps(st)["steps"], mm[0],
		mm[1] / 1000.0, raw_max / 1000.0, falls, r["max_flood"]])
	return mm[1]


func test_fuzz_400x36_1000_hits_timing() -> bool:
	for s in range(1, 4):
		_measure("金属 4%", s, func(sv: int) -> Dictionary: return Fuzz.big_stage(sv, 4))
	# 金属の無い地形: 支えは外周と床の岩盤だけになり、大きな塊が切れて落ちる(重い方の試し。面の作りの決まりで同梱しない形)
	for s in range(1, 3):
		_measure("金属なし", s, func(sv: int) -> Dictionary: return Fuzz.big_stage(sv, 0))
	return true


## Phase 3(R-2 の判断): 同梱の面ごとに、1 step の最大が 4 ms 以内か。時間では落とさず、行を出す(報告に書く)。
func test_shipped_stages_1000_hits_timing() -> bool:
	for dir: String in DirAccess.get_directories_at(ROOT):
		for f: String in DirAccess.get_files_at(ROOT.path_join(dir)):
			if not f.ends_with(".json"):
				continue
			var path := ROOT.path_join(dir).path_join(f)
			var worst := 0
			for s in range(1, 3):
				worst = maxi(worst, _measure(path.get_file(), s, func(_sv: int) -> Dictionary: return StageStore.load_stage(path)["stage"]))
			print("R2_STAGE %s/%s 1 step の最大 %.2f ms(基準 4 ms)%s" % [dir, f, worst / 1000.0, "" if worst <= 4000 else " 超え"])
	return true
