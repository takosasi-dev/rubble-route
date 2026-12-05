# R-2・AC-10: 400 × 36 の地形(Phase 2 から敵 60・樽 40 とガラスの割れ広がり込み)で、でたらめに 1000 回壊し、叩いた tick の world.step() の時間の中央値と最大を出す。
# 同じ種は毎回同じ step になるので、各種を 3 回流して step ごとの最小を取り(同じ PC の他の物による揺れを除く)、その最大を出す。生の最大も出す。
# 時間で落とさない。決まり(INV-3〜6・AC-7・AC-8)は落とす。実行: python tools/gd.py test slow_fuzz(名前を渡した時だけ回る)
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Fuzz := preload("res://tests/fuzz.gd")
const RUNS := 3


## bare なら敵と樽を外す(Phase 1 の数と比べる・Phase 2 の物の重さを分ける)。
func _measure(label: String, seed_value: int, metal_pct: int, bare: bool = false) -> void:
	var best := PackedInt64Array()
	var raw_max := 0
	var r: Dictionary
	for k in RUNS:
		var st := Fuzz.big_stage(seed_value, metal_pct)
		if bare:
			st["enemies"] = []
			st["barrels"] = []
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
	print("R2 %s 種 %d: 1 step 中央 %d us、最大 %.2f ms(3 回の最小)/ 生の最大 %.2f ms、塊が落ちた %d 回、探索の最大 %d マス"
		% [label, seed_value, mm[0], mm[1] / 1000.0, raw_max / 1000.0, falls, r["max_flood"]])


func test_fuzz_400x36_1000_hits_timing() -> bool:
	for s in range(1, 4):
		_measure("金属 4%", s, 4)
	# 金属の無い地形: 支えは外周と床の岩盤だけになり、大きな塊が切れて落ちる(重い方の試し)
	for s in range(1, 3):
		_measure("金属なし", s, 0)
	for s in range(1, 3):
		_measure("金属なし・敵と樽なし", s, 0, true)
	return true
