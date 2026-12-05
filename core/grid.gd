# マス目の正(INV-2)。1 マス 2 バイト(材料・傷)を PackedByteArray で持つ(仕様書 §9.4、添字 = (y * w + x) * 2)。
# 傷の数え方もここで決める: 石は溜め叩きの傷だけ数える・金属と岩盤は壊れない(INV-3)。外は岩盤として答える。
extends RefCounted

const B := preload("res://core/balance.gd")
const EMPTY := 0
const DIRT := 1
const BRICK := 2
const STONE := 3
const GLASS := 4
const METAL := 5
const BEDROCK := 6

# hit() の答え
const NO_EFFECT := 0
const DAMAGED := 1
const BROKEN := 2

var w: int
var h: int
var data := PackedByteArray()


func _init(width: int, height: int) -> void:
	w = width
	h = height
	data.resize(w * h * 2)


static func breakable(m: int) -> bool:
	return m >= DIRT and m <= GLASS


static func anchor(m: int) -> bool:
	return m == METAL or m == BEDROCK


func inside(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < w and y < h


func mat(x: int, y: int) -> int:
	if not inside(x, y):
		return BEDROCK
	return data[(y * w + x) * 2]


func damage(x: int, y: int) -> int:
	if not inside(x, y):
		return 0
	return data[(y * w + x) * 2 + 1]


func set_cell(x: int, y: int, m: int, d: int = 0) -> void:
	var i := (y * w + x) * 2
	data[i] = m
	data[i + 1] = d


## 傷を足す。charged でない傷は石に数えない。壊れたら空にして BROKEN。
func hit(x: int, y: int, amount: int, charged: bool) -> int:
	var m := mat(x, y)
	if not breakable(m) or (m == STONE and not charged):
		return NO_EFFECT
	var d := damage(x, y) + amount
	if d >= B.DURABILITY[m]:
		set_cell(x, y, EMPTY)
		return BROKEN
	set_cell(x, y, m, d)
	return DAMAGED


func count(m: int) -> int:
	var n := 0
	for i in range(0, data.size(), 2):
		if data[i] == m:
			n += 1
	return n
