# テストの面を文字で組む道具: . 空 / D 土 / B れんが / S 石 / G ガラス / M 金属 / # 岩盤。色は balance.TERRAIN_COLORS の表から引く。
# 入力の辞書を作る in_() も置く。テストランナーは test_ で始まるファイルだけ回すので、これは回らない。
extends RefCounted

const B := preload("res://core/balance.gd")
const StageStore := preload("res://core/stage_store.gd")
const World := preload("res://core/world.gd")
const LETTERS := {".": 0, "D": 1, "B": 2, "S": 3, "G": 4, "M": 5, "#": 6}


static func image(rows: Array) -> Image:
	var colors := {}
	for key: String in B.TERRAIN_COLORS:
		colors[B.TERRAIN_COLORS[key]] = Color("#" + key)
	var img := Image.create(rows[0].length(), rows.size(), false, Image.FORMAT_RGB8)
	for y in rows.size():
		for x in rows[y].length():
			img.set_pixel(x, y, colors[LETTERS[rows[y][x]]])
	return img


## 文字の面から World を作る。読めなければ null。
## extra は json に足す項目(barrels・gems・checkpoints・chunk_safe_x など)。
static func world(rows: Array, start: Vector2i, exit: Vector2i, enemies: Array = [], seed_value: int = 1, extra: Dictionary = {}) -> World:
	var doc := {"version": 1, "id": "test", "player_start": [start.x, start.y], "exit": [exit.x, exit.y], "enemies": enemies}
	doc.merge(extra, true)
	var r := StageStore.from_image(doc, image(rows))
	if not r["ok"]:
		push_error(r["error"])
		return null
	return World.new(r["stage"], seed_value)


static func in_(x: int = 0, up: bool = false, down: bool = false, jump: bool = false, smash: bool = false) -> Dictionary:
	return {"x": x, "up": up, "down": down, "jump": jump, "smash": smash}


## 何も押さずに n tick 進め、出た events を返す(どれにも出た tick を "tick" で付ける)。
static func idle(w: World, n: int) -> Array:
	return run(w, n, in_())


## 同じ入力 inp で n tick 進め、出た events を返す(tick 付き)。
static func run(w: World, n: int, inp: Dictionary) -> Array:
	var out: Array = []
	for i in n:
		w.step(inp)
		for e: Dictionary in w.events():
			e["tick"] = w.tick
			out.append(e)
	return out


## 文字の面の一部を書き換えた写し。cells: {Vector2i: 文字}
static func patch(rows: Array, cells: Dictionary) -> Array:
	var out := rows.duplicate()
	for p: Vector2i in cells:
		var r: String = out[p.y]
		out[p.y] = r.substr(0, p.x) + cells[p] + r.substr(p.x + 1)
	return out


## 叩くを n tick 押して離す(離した tick まで)。events を返す。
static func smash(w: World, n: int = 1, up: bool = false, down: bool = false) -> Array:
	var out: Array = []
	for i in n:
		out.append_array(run(w, 1, in_(0, up, down, false, true)))
	out.append_array(run(w, 1, in_(0, up, down)))
	return out


static func of_type(events: Array, type: String) -> Array:
	return events.filter(func(e: Dictionary) -> bool: return e["type"] == type)
