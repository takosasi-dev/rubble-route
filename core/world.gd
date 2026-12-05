# 1 面の全状態と step()(仕様書 §9.2・§9.3)。1 tick の順: ヒットストップ(入力の立ち上がりは貯める)→ 自分 → 叩いた傷 → 敵 → 塊 → 潰す・当たる → 着地 → 支えの数え直し → 出口。
# ui は snapshot() と events() を見て描くだけ。マス目は最初に grid_dump() で受け取り、その後は tile_changed で写す(INV-2)。
# 当たり・体力・状態は ここだけが決める。乱数は core/rng.gd だけ(Phase 1 では使い道が無いが、種は受け取る)。
extends RefCounted

const B := preload("res://core/balance.gd")
const Grid := preload("res://core/grid.gd")
const Support := preload("res://core/support.gd")
const Chunks := preload("res://core/chunks.gd")
const Player := preload("res://core/player.gd")
const Enemies := preload("res://core/enemy_kinds.gd")
const StageStore := preload("res://core/stage_store.gd")
const Rng := preload("res://core/rng.gd")

var stage: Dictionary
var grid: Grid
var support := Support.new()
var chunks: Chunks
var player := Player.new()
var enemies: Array = []
var rng: Rng
var tick := 0
var hitstop_left := 0
var exit_cell := Vector2i.ZERO
var zone := Rect2i()
var _state := "play"  # play / down(体力 0)/ clear(出口)
var _events: Array = []
var _prev_jump := false
var _prev_smash := false
var _buf_jump := false
var _buf_release := false
var _debug_hits: Array = []


func _init(stage_data: Dictionary, seed_value: int) -> void:
	stage = stage_data
	rng = Rng.new(seed_value)
	grid = Grid.new(stage["w"], stage["h"])
	grid.data = (stage["cells"] as PackedByteArray).duplicate()
	chunks = Chunks.new(grid.w, grid.h)
	var s: Vector2i = stage["player_start"]
	player.pos = Vector2((s.x + 0.5) * B.TILE_PX, (s.y + 1) * B.TILE_PX)
	exit_cell = stage["exit"]
	zone = StageStore.exit_zone(exit_cell)
	var id := 1
	for e: Dictionary in stage["enemies"]:
		enemies.append(Enemies.make(id, e["kind"], e["cell"]))
		id += 1


func state() -> String:
	return _state


## 入力の記録(data/replays/*.json)の形: [[続く tick の数, ビット], ...]。ビット: 左 1・右 2・上 4・下 8・跳ぶ 16・叩く 32。
static func bits_from_input(inp: Dictionary) -> int:
	return (1 if inp["x"] < 0 else 0) | (2 if inp["x"] > 0 else 0) | (4 if inp["up"] else 0) | (8 if inp["down"] else 0) \
		| (16 if inp["jump"] else 0) | (32 if inp["smash"] else 0)


static func input_from_bits(b: int) -> Dictionary:
	return {"x": (1 if b & 2 else 0) - (1 if b & 1 else 0), "up": b & 4 != 0, "down": b & 8 != 0, "jump": b & 16 != 0, "smash": b & 32 != 0}


static func encode_inputs(inputs: Array) -> Array:
	var out: Array = []
	for inp: Dictionary in inputs:
		var b := bits_from_input(inp)
		if not out.is_empty() and out[-1][1] == b:
			out[-1][0] += 1
		else:
			out.append([1, b])
	return out


static func decode_inputs(runs: Array) -> Array:
	var out: Array = []
	for r: Array in runs:
		for i in int(r[0]):
			out.append(input_from_bits(int(r[1])))
	return out


## これまでの events を返して空にする。
func events() -> Array:
	var out := _events
	_events = []
	return out


func grid_dump() -> Dictionary:
	return {"w": grid.w, "h": grid.h, "cells": grid.data.duplicate()}


## マス目のマスか、揺れている塊のマスで詰まっているか(外は詰まっている)。
func solid_cell(x: int, y: int) -> bool:
	return grid.mat(x, y) != Grid.EMPTY or chunks.occ_at(x, y) > 0


## 箱がマス目・揺れている塊・落ちている塊のどれかに重なるか(辺が触れるだけなら重ならない)。
func collides(r: Rect2) -> bool:
	var t := float(B.TILE_PX)
	for y in range(int(floorf(r.position.y / t)), int(floorf((r.end.y - 0.001) / t)) + 1):
		for x in range(int(floorf(r.position.x / t)), int(floorf((r.end.x - 0.001) / t)) + 1):
			if solid_cell(x, y):
				return true
	for c: Chunks.Chunk in chunks.list:
		if c.state == Chunks.FALL and _hits_chunk(r, c):
			return true
	return false


static func _hits_chunk(r: Rect2, c: Chunks.Chunk) -> bool:
	if not r.intersects(c.bbox()):
		return false
	var t := float(B.TILE_PX)
	for i in range(0, c.cells.size(), 4):
		var cr := Rect2(c.cells[i] * t, c.cells[i + 1] * t + c.off, t, t)
		if r.intersects(cr):  # 辺が触れるだけは入らない
			return true
	return false


## fuzz とテスト用: 次の step で、このマスを中心に叩く(溜めなら 3×3)。自分が叩くのと同じ道を通る。
func debug_hit(cell: Vector2i, charged: bool) -> void:
	var cells: Array = [cell]
	var t := float(B.TILE_PX)
	var r := Rect2(cell.x * t, cell.y * t, t, t)
	if charged:
		cells = []
		for y in range(cell.y - 1, cell.y + 2):
			for x in range(cell.x - 1, cell.x + 2):
				cells.append(Vector2i(x, y))
		r = Rect2((cell.x - 1) * t, (cell.y - 1) * t, 3 * t, 3 * t)
	_debug_hits.append({"dir": "debug", "charged": charged, "cells": cells, "rect": r})


## 1 tick。inp: {x: -1/0/1, up, down, jump, smash}(押している間 true)。
func step(inp: Dictionary) -> void:
	tick += 1
	var jump_pressed: bool = inp["jump"] and not _prev_jump
	var smash_released: bool = _prev_smash and not inp["smash"]
	_prev_jump = inp["jump"]
	_prev_smash = inp["smash"]
	if hitstop_left > 0:
		hitstop_left -= 1
		_buf_jump = _buf_jump or jump_pressed
		_buf_release = _buf_release or smash_released
		return
	jump_pressed = jump_pressed or _buf_jump
	smash_released = smash_released or _buf_release
	_buf_jump = false
	_buf_release = false
	var hs := 0
	var broken: Array = []
	var pin := {"x": int(inp["x"]), "up": inp["up"], "down": inp["down"], "jump_held": inp["jump"], "jump_pressed": jump_pressed,
		"smash_held": inp["smash"], "smash_released": smash_released}
	if _state == "clear":
		pin = {"x": 0, "up": false, "down": false, "jump_held": false, "jump_pressed": false, "smash_held": false, "smash_released": false}
	var smash := player.update(self, pin)
	if not smash.is_empty():
		hs = maxi(hs, _do_smash(smash, broken))
	for d: Dictionary in _debug_hits:
		hs = maxi(hs, _do_smash(d, broken))
	_debug_hits.clear()
	for e: Enemies.Enemy in enemies:
		e.update(self)
		if not player.down and e.rect().intersects(player.rect()):
			_hurt(signf(player.pos.x - e.pos.x), true)
	var res := chunks.tick(grid, zone, _events)
	for c: Chunks.Chunk in res["moved"]:
		_crush_and_hurt(c)
	var recount: Array = []
	for l: Dictionary in res["landed"]:
		var c: Chunks.Chunk = l["chunk"]
		hs = maxi(hs, mini(c.size() / B.HITSTOP_LAND_CELLS, B.HITSTOP_MAX))
		if c.crushed >= 2:
			_events.append({"type": "multi_crush", "count": c.crushed})
		if not l["into_warn"]:
			recount.append(l)
	# 着地した塊の数え直し(§10)。支えなしなら不具合として数える(出口の周りでマスを消した塊は除く)
	for l: Dictionary in recount:
		var found := support.find_unsupported(grid, l["cells"])
		if not found.is_empty() and (l["chunk"] as Chunks.Chunk).lost == 0:
			chunks.landed_unsupported += 1
		for idx: PackedInt32Array in found:
			chunks.cut(grid, idx, _events)
	# 壊れたマスの上下左右から数え直す(§9.5)
	var starts: Array = []
	for b: Vector2i in broken:
		for d: Vector2i in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			starts.append(b + d)
	for idx: PackedInt32Array in support.find_unsupported(grid, starts):
		chunks.cut(grid, idx, _events)
	if _state == "play" and player.hp <= 0:
		player.down = true
		_state = "down"
	if _state == "play" and player.grounded and int(floorf(player.pos.x / B.TILE_PX)) == exit_cell.x \
			and int(floorf((player.pos.y - 1.0) / B.TILE_PX)) == exit_cell.y:
		_state = "clear"
		_events.append({"type": "stage_clear"})
	hitstop_left = hs


## 叩く(自分の叩くと debug_hit の共通の道)。当たったらヒットストップの長さを返す。
func _do_smash(s: Dictionary, broken: Array) -> int:
	var charged: bool = s["charged"]
	var amount := 2 if charged else 1
	var hit := false
	for c: Vector2i in s["cells"]:
		var oid := chunks.occ_at(c.x, c.y)
		if oid > 0:
			var wr := _hit_warn_cell(chunks.get_chunk(oid), c, amount, charged)
			hit = hit or wr != Grid.NO_EFFECT
			if wr != Grid.BROKEN:
				continue
		var m := grid.mat(c.x, c.y)
		var r := grid.hit(c.x, c.y, amount, charged)
		if r == Grid.BROKEN:
			_events.append({"type": "tile_broken", "x": c.x, "y": c.y, "mat": m})
			_events.append({"type": "tile_changed", "x": c.x, "y": c.y, "mat": 0, "damage": 0})
			broken.append(c)
			hit = true
		elif r == Grid.DAMAGED:
			_events.append({"type": "tile_changed", "x": c.x, "y": c.y, "mat": m, "damage": grid.damage(c.x, c.y)})
			hit = true
	var rect: Rect2 = s["rect"]
	for e: Enemies.Enemy in enemies.duplicate():
		if e.rect().intersects(rect):
			e.hp -= amount
			hit = true
			_events.append({"type": "enemy_hit", "enemy": e.id, "hp": maxi(e.hp, 0)})
			if e.hp <= 0:
				enemies.erase(e)
	var center := rect.get_center()
	_events.append({"type": "smash", "dir": s["dir"], "charged": charged, "hit": hit, "x": center.x, "y": center.y})
	if not hit:
		return 0
	return B.HITSTOP_CHARGED if charged else B.HITSTOP_SMASH


## 揺れている塊のマスを叩く(FR-8)。壊れるなら塊をマス目に戻して BROKEN(続けてマス目のマスとして壊す)。傷だけなら塊のマスに書いて DAMAGED。
func _hit_warn_cell(c: Chunks.Chunk, cell: Vector2i, amount: int, charged: bool) -> int:
	for i in range(0, c.cells.size(), 4):
		if c.cells[i] != cell.x or c.cells[i + 1] != cell.y:
			continue
		var m := c.cells[i + 2]
		if not Grid.breakable(m) or (m == Grid.STONE and not charged):
			return Grid.NO_EFFECT
		if c.cells[i + 3] + amount >= B.DURABILITY[m]:
			chunks.restore(grid, c, _events)
			return Grid.BROKEN
		c.cells[i + 3] += amount
		return Grid.DAMAGED
	return Grid.NO_EFFECT


func _crush_and_hurt(c: Chunks.Chunk) -> void:
	for e: Enemies.Enemy in enemies.duplicate():
		if _hits_chunk(e.rect(), c):
			enemies.erase(e)
			c.crushed += 1
			_events.append({"type": "crush", "enemy": e.id, "by_chunk": c.id})
	if player.down or not _hits_chunk(player.rect(), c):
		return
	# 押し出す向きは塊の中心から遠い側(§9.6)
	var t := float(B.TILE_PX)
	var sum := 0.0
	var left := INF
	var right := -INF
	var pr := player.rect()
	for i in range(0, c.cells.size(), 4):
		var x := c.cells[i] * t
		sum += x + t / 2.0
		var top := c.cells[i + 1] * t + c.off
		if top < pr.end.y and top + t > pr.position.y:
			left = minf(left, x)
			right = maxf(right, x + t)
	var dir := signf(player.pos.x - sum / c.size())
	if dir == 0.0:
		dir = -player.facing
	_hurt(0.0, false)
	for side: float in [dir, -dir]:
		var x := right + B.PLAYER_W / 2.0 + 0.5 if side > 0.0 else left - B.PLAYER_W / 2.0 - 0.5
		var p := Vector2(x, player.pos.y)
		if not collides(player.rect_at(p)):
			player.pos = p
			return


## 体力 −1(当たらない間は減らさない)。knock なら横 dir へ飛ばす。
func _hurt(dir: float, knock: bool) -> void:
	if player.invuln > 0:
		return
	player.hp -= 1
	player.invuln = B.HURT_INVULN_TICKS
	_events.append({"type": "hurt", "hp": maxi(player.hp, 0)})
	if knock:
		player.vel = Vector2((dir if dir != 0.0 else -player.facing) * B.KNOCK_VX, B.KNOCK_VY)
		player.grounded = false


func snapshot() -> Dictionary:
	var cs: Array = []
	for c: Chunks.Chunk in chunks.list:
		var cells: Array = []
		for i in range(0, c.cells.size(), 4):
			cells.append([c.cells[i], c.cells[i + 1], c.cells[i + 2], c.cells[i + 3]])
		cs.append({"id": c.id, "cells": cells, "offset_y": c.off, "state": "warn" if c.state == Chunks.WARN else "fall", "warn_left": c.warn_left})
	var es: Array = []
	for e: Enemies.Enemy in enemies:
		es.append({"id": e.id, "kind": e.kind, "pos": e.pos, "facing": e.facing, "hp": e.hp})
	return {
		"player": {"pos": player.pos, "vel": player.vel, "facing": player.facing, "anim": player.anim(), "hp": player.hp,
			"charge": player.charge, "invuln": player.invuln},
		"chunks": cs, "enemies": es, "gems_left": 0, "tick": tick, "hitstop_left": hitstop_left, "state": _state,
	}
