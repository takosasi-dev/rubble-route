# 揺れている塊・落ちている塊(仕様書 D-4・D-5・§9.6・§10)。切り出し・マス目への戻し・揺れ → 落ちる → 着地・追いついた塊のまとめ・出口の周りで消す(INV-6)。
# 揺れている塊のマスは occ(マスごとの塊の id)に持ち、マス目と同じく「詰まっている」として扱う。落ちている塊はマスの間にあるので occ に入れない。
# 傷と埋まった宝石(grid の 2 バイト目そのまま)は塊のマスに持ち、着地でマス目に戻す。揺れは ヒットストップの間は数えない(world が tick を呼ばない)。
# チェックポイント(FR-15)のために、全部の状態を写して持ち、戻せる(save_state / load_state)。
extends RefCounted

const B := preload("res://core/balance.gd")
const Grid := preload("res://core/grid.gd")

const WARN := 0
const FALL := 1


class Chunk:
	extends RefCounted
	var id := 0
	var cells := PackedInt32Array()  # 1 マス 4 つ: x, y, 材料, 傷と宝石(grid の 2 バイト目。y は落ち始めた所の行。今の位置は y * TILE + off)
	var state := 0
	var warn_left := 0
	var off := 0.0  # 落ちた距離(px)
	var vel := 0.0
	var crushed := 0  # この塊で潰した敵の数(まとめ D-9)
	var lost := 0  # 出口の周りで消したマスの数
	var bottoms := PackedInt32Array()  # 下が塊の外のマスの x, y の組
	var tops := {}  # 列 x → 上が塊の外のマスの行(追いつきの調べに使う)

	func size() -> int:
		return cells.size() / 4

	var x0 := 0  # マスの範囲(行は落ち始めた所の行)。マスが変わったら update_bottoms で作り直す
	var x1 := 0
	var y0 := 0
	var y1 := 0

	func update_bottoms() -> void:
		var have := {}
		x0 = 1 << 30
		y0 = 1 << 30
		x1 = -(1 << 30)
		y1 = -(1 << 30)
		for i in range(0, cells.size(), 4):
			have[Vector2i(cells[i], cells[i + 1])] = true
			x0 = mini(x0, cells[i])
			x1 = maxi(x1, cells[i])
			y0 = mini(y0, cells[i + 1])
			y1 = maxi(y1, cells[i + 1])
		bottoms = PackedInt32Array()
		tops = {}
		for i in range(0, cells.size(), 4):
			if not have.has(Vector2i(cells[i], cells[i + 1] + 1)):
				bottoms.append(cells[i])
				bottoms.append(cells[i + 1])
			if not have.has(Vector2i(cells[i], cells[i + 1] - 1)):
				if not tops.has(cells[i]):
					tops[cells[i]] = PackedInt32Array()
				tops[cells[i]].append(cells[i + 1])

	## 今の位置の外枠(px)。重なりを調べる前に、これで外れる塊を飛ばす
	func bbox() -> Rect2:
		var t := float(B.TILE_PX)
		return Rect2(x0 * t, y0 * t + off, (x1 - x0 + 1) * t, (y1 - y0 + 1) * t)

	## 今の一番下の端(px)。落ちる順を決める
	func bottom_px() -> float:
		return (y1 + 1) * B.TILE_PX + off


var list: Array = []  # Chunk。id の小さい順
var occ := PackedInt32Array()  # 揺れている塊のマスに id(0 = 無し)
var next_id := 1
var w := 0
var h := 0
var landed_unsupported := 0  # 着地の後の数え直しで支えなしだった回数(world が数える。§10 の「不具合」)


func _init(width: int, height: int) -> void:
	w = width
	h = height
	occ.resize(w * h)


func occ_at(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= w or y >= h:
		return 0
	return occ[y * w + x]


func get_chunk(id: int) -> Chunk:
	for c: Chunk in list:
		if c.id == id:
			return c
	return null


## 支えの無いマスの組(添字)をマス目から外し、揺れる塊にする。
func cut(grid: Grid, idx: PackedInt32Array, events: Array) -> Chunk:
	var c := Chunk.new()
	c.id = next_id
	next_id += 1
	c.state = WARN
	c.warn_left = B.COLLAPSE_WARN_TICKS
	for i in idx:
		var x := i % w
		var y := i / w
		c.cells.append_array(PackedInt32Array([x, y, grid.mat(x, y), grid.raw(x, y)]))
		grid.set_cell(x, y, Grid.EMPTY)
		occ[i] = c.id
		events.append({"type": "tile_changed", "x": x, "y": y, "mat": 0, "damage": 0, "gem": 0})
	c.update_bottoms()
	list.append(c)
	events.append({"type": "chunk_warn", "id": c.id, "size": c.size()})
	return c


## 揺れている塊をマス目に戻す(§9.5 の 5)。
func restore(grid: Grid, c: Chunk, events: Array) -> void:
	for i in range(0, c.cells.size(), 4):
		var x := c.cells[i]
		var y := c.cells[i + 1]
		grid.set_cell(x, y, c.cells[i + 2], c.cells[i + 3])
		occ[y * w + x] = 0
		events.append(changed(x, y, c.cells[i + 2], c.cells[i + 3]))
	list.erase(c)


## tile_changed の events(r は grid の 2 バイト目そのまま)。
static func changed(x: int, y: int, m: int, r: int) -> Dictionary:
	return {"type": "tile_changed", "x": x, "y": y, "mat": m, "damage": Grid.dmg_of(r), "gem": Grid.gem_of(r)}


## チェックポイントのための写し(FR-15)。
func save_state() -> Dictionary:
	var cs: Array = []
	for c: Chunk in list:
		var n := Chunk.new()
		for k: String in ["id", "state", "warn_left", "off", "vel", "crushed", "lost"]:
			n.set(k, c.get(k))
		n.cells = c.cells.duplicate()
		n.update_bottoms()
		cs.append(n)
	return {"list": cs, "occ": occ.duplicate()}


func load_state(st: Dictionary) -> void:
	var src: Dictionary = st  # 写しから新しく作る(同じチェックポイントから何度でも戻れるように)
	list = []
	for c: Chunk in src["list"]:
		var n := Chunk.new()
		for k: String in ["id", "state", "warn_left", "off", "vel", "crushed", "lost"]:
			n.set(k, c.get(k))
		n.cells = c.cells.duplicate()
		n.update_bottoms()
		list.append(n)
	occ = (src["occ"] as PackedInt32Array).duplicate()  # next_id は戻さない(id を使い回さない)


func _blocked(grid: Grid, x: int, y: int) -> int:
	## 0 = 空き、-1 = マス目(か外)、正 = 揺れている塊の id
	if grid.mat(x, y) != Grid.EMPTY:
		return -1
	return occ_at(x, y)


## 1 tick 進める。返す物: { moved: [落ちていた塊(着地した物も)], landed: [{chunk, cells: [Vector2i], into_warn: bool}] }
func tick(grid: Grid, zone: Rect2i, events: Array) -> Dictionary:
	var t := float(B.TILE_PX)
	for c: Chunk in list:
		if c.state == WARN:
			c.warn_left -= 1
			if c.warn_left <= 0:
				c.state = FALL
				for i in range(0, c.cells.size(), 4):
					occ[c.cells[i + 1] * w + c.cells[i]] = 0
				events.append({"type": "chunk_fall", "id": c.id})
	var falling: Array = list.filter(func(c: Chunk) -> bool: return c.state == FALL and c.vel >= 0.0)
	falling.sort_custom(func(a: Chunk, b: Chunk) -> bool:
		var pa := a.bottom_px()
		var pb := b.bottom_px()
		return pa > pb if pa != pb else a.id < b.id)  # bottom_px は外枠から引くだけ(並べ替えの比べで重くしない)
	var moved: Array = []
	var landed: Array = []
	var done: Array = []  # この tick に動かし終えた落ちている塊
	for c: Chunk in falling:
		if not list.has(c):
			continue  # まとめで消えた
		c.vel = minf(c.vel + B.CHUNK_G * B.DT, B.CHUNK_MAX_SPEED)
		var want := c.off + c.vel * B.DT
		var limit := want
		var land := false
		# マス目と揺れている塊: 行 y + k が詰まっていたら、off は (k - 1) * TILE まで
		var k0 := int(floorf(c.off / t))
		var k1 := int(ceilf(want / t))
		for j in range(0, c.bottoms.size(), 2):
			var bx := c.bottoms[j]
			var by := c.bottoms[j + 1]
			for k in range(k0 + 1, k1 + 1):
				if _blocked(grid, bx, by + k) != 0:
					var stop := (k - 1) * t
					if stop < limit:
						limit = stop
						land = true
					break
		# 下の落ちている塊に追いつく(§10): その上に乗せてまとめ、遅い方の速さにする
		var onto: Chunk = null
		for o: Chunk in done:
			if o.x1 < c.x0 or o.x0 > c.x1:
				continue
			for j in range(0, c.bottoms.size(), 2):
				var bx := c.bottoms[j]
				var by := c.bottoms[j + 1]
				var my_bottom := (by + 1) * t + c.off
				for oy: int in o.tops.get(bx, PackedInt32Array()):
					var top := oy * t + o.off
					if top >= my_bottom - 0.01:
						var allowed := top - (by + 1) * t
						if allowed <= limit:
							limit = maxf(allowed, c.off)
							onto = o
							land = false
		if onto != null:
			c.off = limit
			var shift := int(round((c.off - onto.off) / t))
			for i in range(0, c.cells.size(), 4):
				onto.cells.append_array(PackedInt32Array([c.cells[i], c.cells[i + 1] + shift, c.cells[i + 2], c.cells[i + 3]]))
			onto.vel = minf(onto.vel, c.vel)
			onto.crushed += c.crushed
			onto.lost += c.lost
			onto.update_bottoms()
			list.erase(c)
			moved.erase(c)
			continue
		c.off = limit
		_drop_in_zone(c, zone, events)
		if c.size() == 0:
			list.erase(c)
			continue
		moved.append(c)
		if land:
			landed.append(_land(grid, c, events))
		else:
			done.append(c)
	return {"moved": moved, "landed": landed}


## 落ちている塊を全部、今の位置で砕いて破片にする(ボスに当たった塊。tile_broken を出す。宝石は world が出す)。
func shatter(c: Chunk, events: Array) -> void:
	var t := float(B.TILE_PX)
	for i in range(0, c.cells.size(), 4):
		events.append({"type": "tile_broken", "x": c.cells[i], "y": int(round((c.cells[i + 1] * t + c.off) / t)), "mat": c.cells[i + 2],
			"gem": Grid.gem_of(c.cells[i + 3])})
	list.erase(c)


## 出口の周りに掛かったマスを消して破片にする(INV-6)。
func _drop_in_zone(c: Chunk, zone: Rect2i, events: Array) -> void:
	var t := float(B.TILE_PX)
	var keep := PackedInt32Array()
	var removed := false
	for i in range(0, c.cells.size(), 4):
		var x := c.cells[i]
		var top := c.cells[i + 1] * t + c.off
		var inside := x >= zone.position.x and x < zone.end.x and top < zone.end.y * t and top + t > zone.position.y * t
		if inside:
			removed = true
			c.lost += 1
			events.append({"type": "tile_broken", "x": x, "y": int(round(top / t)), "mat": c.cells[i + 2],
				"gem": Grid.gem_of(c.cells[i + 3]), "zone": true})
		else:
			keep.append_array(c.cells.slice(i, i + 4))
	if removed:
		c.cells = keep
		c.update_bottoms()


## 着地: マス目に戻す。下が揺れている塊だけなら、その塊にまとめる(§10)。
func _land(grid: Grid, c: Chunk, events: Array) -> Dictionary:
	var t := float(B.TILE_PX)
	var k := int(round(c.off / t))
	var warn_ids: Array = []
	var on_grid := false
	for j in range(0, c.bottoms.size(), 2):
		var b := _blocked(grid, c.bottoms[j], c.bottoms[j + 1] + k + 1)
		if b < 0:
			on_grid = true
		elif b > 0 and not warn_ids.has(b):
			warn_ids.append(b)
	var cells: Array = []
	events.append({"type": "chunk_land", "id": c.id, "size": c.size()})
	list.erase(c)
	if not on_grid and not warn_ids.is_empty():
		warn_ids.sort()
		var into := get_chunk(warn_ids[0])
		for i in range(0, c.cells.size(), 4):
			var x := c.cells[i]
			var y := c.cells[i + 1] + k
			into.cells.append_array(PackedInt32Array([x, y, c.cells[i + 2], c.cells[i + 3]]))
			occ[y * w + x] = into.id
			cells.append(Vector2i(x, y))
		into.update_bottoms()
		return {"chunk": c, "cells": cells, "into_warn": true}
	for i in range(0, c.cells.size(), 4):
		var x := c.cells[i]
		var y := c.cells[i + 1] + k
		grid.set_cell(x, y, c.cells[i + 2], c.cells[i + 3])
		cells.append(Vector2i(x, y))
		events.append(changed(x, y, c.cells[i + 2], c.cells[i + 3]))
	return {"chunk": c, "cells": cells, "into_warn": false}
