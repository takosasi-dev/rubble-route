# core の土台のテスト: 種つきの乱数が同じ種で同じ列になる・範囲を守る(共通 §3)。
# 写し元: knock-chain の tests/test_core.gd(コミット 242bcba)。
extends "res://tests/suite.gd"

const Rng := preload("res://core/rng.gd")
const B := preload("res://core/balance.gd")


func test_rng_same_seed_same_sequence() -> bool:
	var a := Rng.new(12345)
	var b := Rng.new(12345)
	var c := Rng.new(54321)
	var sa: Array = []
	var sb: Array = []
	var sc: Array = []
	for i in 1000:
		sa.append(a.next_u32())
		sb.append(b.next_u32())
		sc.append(c.next_u32())
	eq(sa, sb, "同じ種の列")
	ok(sa != sc, "違う種で同じ列になった")
	return true


func test_rng_known_values() -> bool:
	# 整数の演算だけなので、どの PC でも同じ値になる。最初の 3 つを固定して、作りを変えたら気づけるようにする
	var r := Rng.new(1)
	eq([r.next_u32(), r.next_u32(), r.next_u32()], [270369, 67634689, 2647435461], "種 1 の最初の 3 つ")
	return true


func test_rng_ranges() -> bool:
	var r := Rng.new(7)
	for i in 5000:
		var n := r.range_int(6)
		var u := r.unit()
		if n < 0 or n >= 6 or u < 0.0 or u >= 1.0:
			errors.append("範囲の外: %d %f" % [n, u])
			break
	r = Rng.new(0)
	ok(r.next_u32() != 0, "種 0 で 0 が続く")
	return true


func test_balance_tick() -> bool:
	eq(B.TICK_HZ, 120, "1 tick = 1/120 秒(共通 §3)")
	ok(B.MAX_STEPS_PER_FRAME >= 1, "1 フレームの上限")
	return true
