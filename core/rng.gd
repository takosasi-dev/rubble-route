# 種つきの乱数(xorshift32)。core はこれだけを使い、randf() などの全体の乱数を使わない(共通 §3)。
# 写し元: knock-chain の core/rng.gd(コミット 242bcba)。
# 同じ種なら、どの PC でも同じ列になる(整数の演算だけで作る)。
extends RefCounted

var _s: int


func _init(seed_value: int) -> void:
	_s = seed_value & 0xFFFFFFFF
	if _s == 0:
		_s = 0x9E3779B9


func next_u32() -> int:
	var x := _s
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0xFFFFFFFF
	_s = x & 0xFFFFFFFF
	return _s


## 0 以上 n 未満の整数。
func range_int(n: int) -> int:
	return next_u32() % n


## 0 以上 1 未満。
func unit() -> float:
	return float(next_u32()) / 4294967296.0
