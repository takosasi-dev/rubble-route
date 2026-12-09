# 1 面の全状態と step()(仕様書 §9.2・§9.3)。1 tick の順: やり直し → ヒットストップ(入力の立ち上がりは貯める)→ ガラスの割れ広がり → 樽 → 自分 → 叩いた傷 →
# 敵 → 弾 → 塊 → 潰す・当たる(ボスに当たった塊は砕ける)→ 着地(下のガラスが割れる)→ 支えの数え直し → 宝石 → チェックポイント → 出口と評価。
# マスを壊す道は _damage_cells の 1 本だけ。マスを足す道はボスがぶつかった時の吊り岩の戻し(_refill)だけ。出口はボスが居る間は開かない。
# ui は snapshot() と events() を見て描くだけ(マス目は grid_dump() と tile_changed で写す INV-2)。当たり・体力・状態はここだけが決める。乱数は core/rng.gd だけ。
extends RefCounted

const B := preload("res://core/balance.gd")
const Grid := preload("res://core/grid.gd")
const Support := preload("res://core/support.gd")
const Chunks := preload("res://core/chunks.gd")
const Player := preload("res://core/player.gd")
const Enemies := preload("res://core/enemy_kinds.gd")
const StageStore := preload("res://core/stage_store.gd")
const Rng := preload("res://core/rng.gd")
const Grade := preload("res://core/grade.gd")
const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]

var stage: Dictionary
var grid: Grid
var support := Support.new()
var chunks: Chunks
var player := Player.new()
var enemies: Array = []
var barrels: Array = []  # {id, pos: 足元の真ん中(px), vel, thrown: 投げられた物, fuse: 0 = 点いていない / 1 = 次の tick に爆発}
var shots: Array = []  # {pos, vel, age}
var free_gems: Array = []  # 出ている宝石 {id, pos: 真ん中(px)}。埋まった宝石はマス目(grid の 2 バイト目)にある
var gems_taken: Array = []  # 拾った宝石の id
var gems_total := 0
var checkpoints: Array = []  # Vector2i
var cp_index := -1  # 最後に通ったチェックポイント(-1 = まだ。やり直しは最初から)
var rng: Rng
var tick := 0
var hitstop_left := 0
var exit_cell := Vector2i.ZERO
var zone := Rect2i()
var clear_info: Dictionary = {}  # 出口に着いた時の {grade, gems, gems_total, seconds}
var _state := "play"  # play / down(体力 0)/ clear(出口)
var _events: Array = []
var _prev_jump := false
var _prev_smash := false
var _buf_jump := false
var _buf_release := false
var _debug_hits: Array = []
var _broken: Array = []  # この tick に壊れたマス(支えの数え直しの始点)
var _glass: Array = []  # 割れ広がりの待ち {cells: [Vector2i], left: tick}
var _next_barrel := 1
var _restart_hold := 0
var _down_ticks := 0
var _save: Dictionary  # 最後のチェックポイント(か最初)の写し(FR-15)
var _fall_cols := {}  # 列 → その列に掛かる落ちている塊(collides の下調べ。敵と樽が毎 tick 何度も呼ぶので、塊の全部を見ない)
var _fall_dirty := true  # 塊が動いた(chunks.tick・やり直し)ら作り直す
var _refill: Array = []  # 面の json の refill(Rect2i)。ボスがぶつかると、この中の最初の地形のマスを戻す


func _init(stage_data: Dictionary, seed_value: int) -> void:
	stage = stage_data
	rng = Rng.new(seed_value)
	grid = Grid.new(stage["w"], stage["h"])
	grid.data = (stage["cells"] as PackedByteArray).duplicate()
	chunks = Chunks.new(grid.w, grid.h)
	exit_cell = stage["exit"]
	zone = StageStore.exit_zone(exit_cell)
	var id := 1
	for e: Dictionary in stage.get("enemies", []):
		enemies.append(Enemies.make(id, e))
		id += 1
	for c: Vector2i in stage.get("barrels", []):
		_add_barrel(_feet(c), Vector2.ZERO, false)
	for g: Dictionary in stage.get("free_gems", []):
		free_gems.append({"id": g["id"], "pos": _center(g["cell"])})
	gems_total = stage.get("gems_total", 0)
	checkpoints = stage.get("checkpoints", [])
	_refill = stage.get("refill", [])
	player.pos = _feet(stage["player_start"])
	_save = _save_state(stage["player_start"])


func state() -> String:
	return _state


static func _feet(c: Vector2i) -> Vector2:
	return Vector2((c.x + 0.5) * B.TILE_PX, (c.y + 1) * B.TILE_PX)


static func _center(c: Vector2i) -> Vector2:
	return (Vector2(c) + Vector2(0.5, 0.5)) * B.TILE_PX


static func _cell_of(p: Vector2) -> Vector2i:
	return Vector2i(int(floorf(p.x / B.TILE_PX)), int(floorf(p.y / B.TILE_PX)))


## 入力の記録(data/replays/*.json)の形: [[続く tick の数, ビット], ...]。ビット: 左 1・右 2・上 4・下 8・跳ぶ 16・叩く 32・やり直し 64。
static func bits_from_input(inp: Dictionary) -> int:
	return (1 if inp["x"] < 0 else 0) | (2 if inp["x"] > 0 else 0) | (4 if inp["up"] else 0) | (8 if inp["down"] else 0) \
		| (16 if inp["jump"] else 0) | (32 if inp["smash"] else 0) | (64 if inp.get("restart", false) else 0)


static func input_from_bits(b: int) -> Dictionary:
	return {"x": (1 if b & 2 else 0) - (1 if b & 1 else 0), "up": b & 4 != 0, "down": b & 8 != 0, "jump": b & 16 != 0, "smash": b & 32 != 0,
		"restart": b & 64 != 0}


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
	var gw := grid.w
	var data := grid.data
	var occ := chunks.occ
	for y in range(int(floorf(r.position.y / t)), int(floorf((r.end.y - 0.001) / t)) + 1):
		for x in range(int(floorf(r.position.x / t)), int(floorf((r.end.x - 0.001) / t)) + 1):
			if x < 0 or y < 0 or x >= gw or y >= grid.h:
				return true  # 外は詰まっている
			var i := y * gw + x
			if data[i * 2] != Grid.EMPTY or occ[i] > 0:  # solid_cell と同じ(敵と樽が毎 tick 何度も呼ぶので関数を呼ばずに読む)
				return true
	if _fall_dirty:
		_fall_dirty = false
		_fall_cols.clear()
		for c: Chunks.Chunk in chunks.list:
			if c.state == Chunks.FALL:
				for x in range(c.x0, c.x1 + 1):
					if not _fall_cols.has(x):
						_fall_cols[x] = []
					_fall_cols[x].append(c)
	if _fall_cols.is_empty():
		return false
	for x in range(int(floorf(r.position.x / t)), int(floorf((r.end.x - 0.001) / t)) + 1):
		for c: Chunks.Chunk in _fall_cols.get(x, []):
			if _hits_chunk(r, c):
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


## 点 c から箱 r までの近さが dist 以下か(爆発・弾の当たり)。
static func _near(r: Rect2, c: Vector2, dist: float) -> bool:
	var q := Vector2(clampf(c.x, r.position.x, r.end.x), clampf(c.y, r.position.y, r.end.y))
	return q.distance_to(c) <= dist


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


## 1 tick。inp: {x: -1/0/1, up, down, jump, smash, restart}(押している間 true。restart は無くてもよい)。
func step(inp: Dictionary) -> void:
	tick += 1
	_restart_hold = _restart_hold + 1 if inp.get("restart", false) else 0
	if _state != "clear" and (_restart_hold >= B.RESTART_HOLD_TICKS or (_state == "down" and _down_ticks >= B.DOWN_RESPAWN_TICKS)):
		_respawn()
		return
	if _state == "down":
		_down_ticks += 1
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
	var ev0 := _events.size()
	var hs := 0
	_broken = []
	var pin := {"x": int(inp["x"]), "up": inp["up"], "down": inp["down"], "jump_held": inp["jump"], "jump_pressed": jump_pressed,
		"smash_held": inp["smash"], "smash_released": smash_released}
	if _state == "clear":
		pin = {"x": 0, "up": false, "down": false, "jump_held": false, "jump_pressed": false, "smash_held": false, "smash_released": false}
	_update_glass()  # 叩くより先: この tick に割れたガラスの隣・点いた樽は、次の tick から数える
	_update_barrels()
	var smash := player.update(self, pin)
	if not smash.is_empty():
		hs = maxi(hs, _do_smash(smash))
	for d: Dictionary in _debug_hits:
		hs = maxi(hs, _do_smash(d))
	_debug_hits.clear()
	for e: Enemies.Enemy in enemies.duplicate():  # update の中で消える敵は自分だけ(_defeat は下で呼ぶ)
		if e.update(self):
			_defeat(e, "fall")  # 壁を失った turret が落ちて着地した(§9.9)
		elif not player.down and e.solid() and e.rect().intersects(player.rect()):
			_hurt(signf(player.pos.x - e.pos.x), true)
	_update_shots()
	var res := chunks.tick(grid, zone, _events)
	_fall_dirty = true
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
	# 着地の時、下のガラスは割れる(FR-10)。数え直しの後に割るので、上の塊は割れたマスからの数え直しで揺れてから落ちる(INV-5)
	for l: Dictionary in recount:
		for c: Vector2i in l["cells"]:
			_rebury(c)
			var below := c + Vector2i(0, 1)
			if grid.mat(below.x, below.y) == Grid.GLASS:
				_damage_cells([below], B.DURABILITY[Grid.GLASS], true)
	# 壊れたマスの上下左右から数え直す(§9.5)
	var starts: Array = []
	for b: Vector2i in _broken:
		for d: Vector2i in DIRS:
			starts.append(b + d)
	for idx: PackedInt32Array in support.find_unsupported(grid, starts):
		chunks.cut(grid, idx, _events)
	_update_gems(ev0)
	_update_checkpoints()
	if _state == "play" and player.hp <= 0:
		player.down = true
		_state = "down"
		_down_ticks = 0
	if _state == "play" and player.grounded and not boss_alive() and int(floorf(player.pos.x / B.TILE_PX)) == exit_cell.x \
			and int(floorf((player.pos.y - 1.0) / B.TILE_PX)) == exit_cell.y:
		_clear()
	hitstop_left = hs


func _clear() -> void:
	_state = "clear"
	var secs := tick * B.DT
	clear_info = {"grade": Grade.grade(gems_taken.size(), gems_total, secs, float(stage.get("par_seconds", 0.0))),
		"gems": gems_taken.size(), "gems_total": gems_total, "seconds": secs}
	var e := {"type": "stage_clear"}
	e.merge(clear_info)
	_events.append(e)


## 叩く(自分の叩くと debug_hit の共通の道)。当たったらヒットストップの長さを返す。
func _do_smash(s: Dictionary) -> int:
	var charged: bool = s["charged"]
	var amount := 2 if charged else 1
	var hit := _damage_cells(s["cells"], amount, charged)
	var rect: Rect2 = s["rect"]
	for e: Enemies.Enemy in enemies.duplicate():
		if not e.solid() or not e.rect().intersects(rect):
			continue
		if e.smash_immune():
			_events.append({"type": "enemy_block", "enemy": e.id})  # turret は叩けない・armored は叩いても倒れない
			continue
		e.hp -= amount
		hit = true
		_events.append({"type": "enemy_hit", "enemy": e.id, "hp": maxi(e.hp, 0)})
		if e.hp <= 0:
			_defeat(e, "smash")
	for b: Dictionary in barrels:
		if b["fuse"] == 0 and _barrel_rect(b).intersects(rect):
			b["fuse"] = 1  # 叩くと次の tick に爆発(FR-6)
			hit = true
	var center := rect.get_center()
	_events.append({"type": "smash", "dir": s["dir"], "charged": charged, "hit": hit, "x": center.x, "y": center.y})
	if not hit:
		return 0
	return B.HITSTOP_CHARGED if charged else B.HITSTOP_SMASH


## マスを壊す道は全部ここ(叩く・溜め叩き・樽・ガラスの割れ広がりと着地・digger)。揺れている塊のマスも数える(FR-8)。何かに効いたら true。
func _damage_cells(cells: Array, amount: int, charged: bool) -> bool:
	var hit := false
	for c: Vector2i in cells:
		var oid := chunks.occ_at(c.x, c.y)
		if oid > 0:
			var wr := _hit_warn_cell(chunks.get_chunk(oid), c, amount, charged)
			hit = hit or wr != Grid.NO_EFFECT
			if wr != Grid.BROKEN:
				continue
		var m := grid.mat(c.x, c.y)
		var gem := grid.gem(c.x, c.y)
		var r := grid.hit(c.x, c.y, amount, charged)
		if r == Grid.BROKEN:
			_events.append({"type": "tile_broken", "x": c.x, "y": c.y, "mat": m, "gem": gem})
			_events.append(Chunks.changed(c.x, c.y, Grid.EMPTY, 0))
			_broken.append(c)
			if m == Grid.GLASS:  # 隣のガラスは GLASS_SPREAD_TICKS 後に割れる(FR-5。1 回に 1 段 §10)
				_glass.append({"cells": DIRS.map(func(d: Vector2i) -> Vector2i: return c + d), "left": B.GLASS_SPREAD_TICKS})
			hit = true
		elif r == Grid.DAMAGED:
			_events.append(Chunks.changed(c.x, c.y, m, grid.raw(c.x, c.y)))
			hit = true
	return hit


## 揺れている塊のマスを叩く(FR-8)。壊れるなら塊をマス目に戻して BROKEN(続けてマス目のマスとして壊す)。傷だけなら塊のマスに書いて DAMAGED。
func _hit_warn_cell(c: Chunks.Chunk, cell: Vector2i, amount: int, charged: bool) -> int:
	for i in range(0, c.cells.size(), 4):
		if c.cells[i] != cell.x or c.cells[i + 1] != cell.y:
			continue
		var m := c.cells[i + 2]
		if not Grid.breakable(m) or (m == Grid.STONE and not charged):
			return Grid.NO_EFFECT
		var d := Grid.dmg_of(c.cells[i + 3]) + amount
		if d >= B.DURABILITY[m]:
			chunks.restore(grid, c, _events)
			return Grid.BROKEN
		c.cells[i + 3] = Grid.pack(d, Grid.gem_of(c.cells[i + 3]))
		return Grid.DAMAGED
	return Grid.NO_EFFECT


## マス目か揺れている塊にあるマスの材料。
func _mat_at(c: Vector2i) -> int:
	var oid := chunks.occ_at(c.x, c.y)
	if oid == 0:
		return grid.mat(c.x, c.y)
	var ch := chunks.get_chunk(oid)
	for i in range(0, ch.cells.size(), 4):
		if ch.cells[i] == c.x and ch.cells[i + 1] == c.y:
			return ch.cells[i + 2]
	return Grid.EMPTY


func _update_glass() -> void:
	var due: Array = []
	for g: Dictionary in _glass:
		g["left"] -= 1
		if g["left"] <= 0:
			due.append_array(g["cells"])
	_glass = _glass.filter(func(g: Dictionary) -> bool: return g["left"] > 0)
	for c: Vector2i in due:
		if _mat_at(c) == Grid.GLASS:
			_damage_cells([c], B.DURABILITY[Grid.GLASS], true)


func _crush_and_hurt(c: Chunks.Chunk) -> void:
	var bb := c.bbox()  # 外枠で先に外す(落ちている塊ごとに敵と樽の全部を見るので)
	for e: Enemies.Enemy in enemies.duplicate():
		var er := e.rect()
		if e.solid() and er.intersects(bb) and _hits_chunk(er, c):
			if e.is_boss():
				if chunks.list.has(c):  # 着地した後の塊では削らない
					_boss_hit(e, c)
				return
			c.crushed += 1
			_events.append({"type": "crush", "enemy": e.id, "by_chunk": c.id})
			_defeat(e, "crush")
	for b: Dictionary in barrels:
		if b["fuse"] == 0:
			var br := _barrel_rect(b)
			if br.intersects(bb) and _hits_chunk(br, c):
				b["fuse"] = 1  # 塊が当たると爆発(FR-6)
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
	if not _chunk_safe(player.pos.x):
		_hurt(0.0, false)
	for side: float in [dir, -dir]:
		var x := right + B.PLAYER_W / 2.0 + 0.5 if side > 0.0 else left - B.PLAYER_W / 2.0 - 0.5
		var p := Vector2(x, player.pos.y)
		if not collides(player.rect_at(p)):
			player.pos = p
			return


## 面の chunk_safe_x(仕様書 §1 の区間 2)の列の中なら、塊に当たっても体力を減らさない(押し出しはする)。
func _chunk_safe(px: float) -> bool:
	var col := int(floorf(px / B.TILE_PX))
	for r: Vector2i in stage.get("chunk_safe_x", []):
		if col >= r.x and col <= r.y:
			return true
	return false


## 体力 −1(当たらない間・出口の後・倒れた後は減らさない)。knock なら横 dir へ飛ばす。
func _hurt(dir: float, knock: bool) -> void:
	if player.invuln > 0 or _state != "play":
		return
	player.hp -= 1
	player.invuln = B.HURT_INVULN_TICKS
	_events.append({"type": "hurt", "hp": maxi(player.hp, 0)})
	if knock:
		player.vel = Vector2((dir if dir != 0.0 else -player.facing) * B.KNOCK_VX, B.KNOCK_VY)
		player.grounded = false


## 落ちている塊がボスに当たった: 体力 −1、塊は砕けて破片になる(1 つの塊で削るのは 1 回。塊でボスを埋めない)。
func _boss_hit(e: Enemies.Enemy, c: Chunks.Chunk) -> void:
	chunks.shatter(c, _events)
	_fall_dirty = true
	e.hp -= 1
	_events.append({"type": "boss_hit", "enemy": e.id, "hp": maxi(e.hp, 0), "x": e.pos.x, "y": e.pos.y - e.size().y / 2.0})
	if e.hp <= 0:
		_defeat(e, "crush")


func boss_alive() -> bool:
	return enemies.any(func(e: Enemies.Enemy) -> bool: return e.is_boss())


func _defeat(e: Enemies.Enemy, by: String) -> void:
	enemies.erase(e)
	_events.append({"type": "enemy_down", "enemy": e.id, "kind": e.kind, "by": by})


# --- 敵が world に頼む事(enemy_kinds.gd が呼ぶ) ---

func enemy_warn(e: Enemies.Enemy) -> void:
	_events.append({"type": "enemy_warn", "enemy": e.id, "kind": e.kind})


## ボスが壁・柱にぶつかった。揺れの events を出し、refill の中の空いたマスに最初の地形を戻す(吊り岩の補充。落とせる塊が尽きて詰まない)。
## 自分・敵・樽・落ちている塊・揺れている塊に重なるマスは戻さない。戻したマスは支えを数え直す(支えが無ければ揺れてから落ちる)。
func boss_bump(e: Enemies.Enemy) -> void:
	_events.append({"type": "boss_bump", "enemy": e.id})
	var t := float(B.TILE_PX)
	var init: PackedByteArray = stage["cells"]
	var back: Array = []
	for r: Rect2i in _refill:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var i := (y * grid.w + x) * 2
				if not Grid.breakable(init[i]) or grid.mat(x, y) != Grid.EMPTY or chunks.occ_at(x, y) > 0:
					continue
				var cr := Rect2(x * t, y * t, t, t)
				if collides(cr) or cr.intersects(player.rect()) or enemies.any(func(o: Enemies.Enemy) -> bool: return o.rect().intersects(cr)) \
						or barrels.any(func(b: Dictionary) -> bool: return _barrel_rect(b).intersects(cr)):
					continue
				grid.set_cell(x, y, init[i], init[i + 1])
				_events.append(Chunks.changed(x, y, init[i], init[i + 1]))
				back.append(Vector2i(x, y))
	if back.is_empty():
		return
	_events.append({"type": "refill", "count": back.size()})
	for idx: PackedInt32Array in support.find_unsupported(grid, back):
		chunks.cut(grid, idx, _events)


## boss_2 が降りた: ぶつかった時と同じ揺れと吊り岩の戻し。同じ床に立っている自分(BOSS2_SHOCK_CELLS 列の中)に地面の揺れが当たる(跳ぶか柱に乗ればよける)。
func boss_land(e: Enemies.Enemy) -> void:
	boss_bump(e)
	var t := float(B.TILE_PX)
	if not player.down and player.grounded and absf(player.pos.y - e.pos.y) < t / 2.0 \
			and absf(player.pos.x - e.pos.x) <= B.BOSS2_SHOCK_CELLS * t:
		_hurt(signf(player.pos.x - e.pos.x), true)


## ボスの動きの events(boss_leap・boss_dive・boss_emerge)。
func boss_event(e: Enemies.Enemy, type: String) -> void:
	_events.append({"type": type, "enemy": e.id, "x": e.pos.x, "y": e.pos.y})


func dig(cell: Vector2i) -> void:
	_damage_cells([cell], 1, false)


## boss_4 が前の壊せるマスを掘り抜く(石も 1 回で壊れる)。
func drill(cells: Array) -> void:
	_damage_cells(cells, B.BOSS4_DRILL_DAMAGE, true)


## マス目か揺れている塊にあるマスの材料(敵が前を見る)。
func mat_at(c: Vector2i) -> int:
	return _mat_at(c)


func spawn_shot(e: Enemies.Enemy, pos: Vector2, vel: Vector2) -> void:
	shots.append({"pos": pos, "vel": vel, "age": 0})
	_events.append({"type": "shot", "enemy": e.id, "x": pos.x, "y": pos.y})


func throw_barrel(e: Enemies.Enemy, pos: Vector2, vel: Vector2) -> void:
	_add_barrel(pos, vel, true)
	_events.append({"type": "throw", "enemy": e.id, "x": pos.x, "y": pos.y})


# --- 樽・弾(FR-6・§9.9) ---

func _add_barrel(pos: Vector2, vel: Vector2, thrown: bool) -> void:
	barrels.append({"id": _next_barrel, "pos": pos, "vel": vel, "thrown": thrown, "fuse": 0})
	_next_barrel += 1


static func _barrel_rect(b: Dictionary) -> Rect2:
	var p: Vector2 = b["pos"]
	return Rect2(p.x - B.BARREL_W / 2.0, p.y - B.BARREL_H, B.BARREL_W, B.BARREL_H)


static func _barrel_rect_at(p: Vector2) -> Rect2:
	return Rect2(p.x - B.BARREL_W / 2.0, p.y - B.BARREL_H, B.BARREL_W, B.BARREL_H)


## 点いた樽は爆発し、他は落ちる・飛ぶ。投げられた樽は、マス目・塊・自分に当たると点く。爆発で点いた樽は次の tick に爆発する(§10)。
func _update_barrels() -> void:
	var lit: Array = barrels.filter(func(b: Dictionary) -> bool: return b["fuse"] > 0)
	for b: Dictionary in lit:
		b["fuse"] -= 1
		if b["fuse"] == 0:
			_explode(b)
	for b: Dictionary in barrels:
		if b["fuse"] > 0:
			continue
		var v: Vector2 = b["vel"]
		v.y = minf(v.y + B.GRAVITY * B.DT, B.MAX_FALL)
		var want: Vector2 = b["pos"] + (v * B.DT if b["thrown"] else Vector2(0, v.y * B.DT))
		var r := _barrel_rect_at(want)
		if b["thrown"]:
			if collides(r) or (not player.down and r.intersects(player.rect())):
				b["fuse"] = 1
				b["vel"] = Vector2.ZERO
				continue
		elif collides(r):
			var snap := Vector2(want.x, floorf(want.y / B.TILE_PX) * B.TILE_PX)  # 床の上の端にそろえる
			want = snap if v.y > 0.0 and not collides(_barrel_rect_at(snap)) else b["pos"]
			v.y = 0.0
		b["pos"] = want
		b["vel"] = v


func _explode(b: Dictionary) -> void:
	var t := float(B.TILE_PX)
	var c: Vector2 = b["pos"] - Vector2(0, B.BARREL_H / 2.0)
	var cc := _cell_of(c)
	var rad := B.BARREL_RADIUS_CELLS
	var cells: Array = []
	for dy in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			if dx * dx + dy * dy <= rad * rad:
				cells.append(cc + Vector2i(dx, dy))
	barrels.erase(b)
	_events.append({"type": "explode", "x": c.x, "y": c.y, "radius": rad})
	_damage_cells(cells, B.BARREL_DAMAGE, true)  # 金属と岩盤は grid.hit が壊さない(INV-3)
	var reach := (rad + 0.5) * t
	for e: Enemies.Enemy in enemies.duplicate():
		if not e.blast_immune() and _near(e.rect(), c, reach):  # armored とボスは崩れでしか倒れない(§9.9)
			_defeat(e, "explode")
	if not player.down and _near(player.rect(), c, reach):
		_hurt(signf(player.pos.x - c.x), true)
	for o: Dictionary in barrels:
		if o["fuse"] == 0 and _near(_barrel_rect(o), c, reach):
			o["fuse"] = 1


func _update_shots() -> void:
	for s: Dictionary in shots.duplicate():
		s["pos"] += s["vel"] * B.DT
		s["age"] += 1
		var cell := _cell_of(s["pos"])
		if solid_cell(cell.x, cell.y) or s["age"] > B.SHOT_MAX_TICKS:
			shots.erase(s)
		elif not player.down and _near(player.rect(), s["pos"], B.SHOT_R):
			shots.erase(s)
			_hurt(signf(s["vel"].x), true)


# --- 宝石・チェックポイント(D-11・FR-14・FR-15) ---

## この tick に壊れたマスの宝石を出す(出口の周りで消えた塊の宝石は出口の前に置く §10)。自分が触れたら拾う。
func _update_gems(ev0: int) -> void:
	for i in range(ev0, _events.size()):
		var e: Dictionary = _events[i]
		if e["type"] == "tile_broken" and int(e.get("gem", 0)) > 0:
			var cell := Vector2i(e["x"], e["y"])
			if e.get("zone", false):
				cell = Vector2i(exit_cell.x - 1, exit_cell.y)
			free_gems.append({"id": e["gem"], "pos": _center(cell)})
	if player.down:
		return
	var pr := player.rect()
	for g: Dictionary in free_gems.duplicate():
		if pr.intersects(Rect2(g["pos"] - Vector2.ONE * B.GEM_BOX / 2.0, Vector2.ONE * B.GEM_BOX)):
			free_gems.erase(g)
			gems_taken.append(g["id"])
			_events.append({"type": "gem", "id": g["id"]})


## 着地した塊のマスに出ている宝石があれば、そのマスに埋め直す(塊の中に取り残さない)。
func _rebury(c: Vector2i) -> void:
	for g: Dictionary in free_gems:
		if _cell_of(g["pos"]) == c and grid.gem(c.x, c.y) == 0:
			grid.set_cell(c.x, c.y, grid.mat(c.x, c.y), Grid.pack(grid.damage(c.x, c.y), g["id"]))
			_events.append(Chunks.changed(c.x, c.y, grid.mat(c.x, c.y), grid.raw(c.x, c.y)))
			free_gems.erase(g)
			return


func _update_checkpoints() -> void:
	if player.down or _state != "play":
		return
	var t := float(B.TILE_PX)
	for i in range(cp_index + 1, checkpoints.size()):
		var c: Vector2i = checkpoints[i]
		if player.rect().intersects(Rect2(c.x * t, c.y * t, t, t)):
			cp_index = i
			_save = _save_state(c)
			_events.append({"type": "checkpoint", "index": i})


## 地形・塊・敵・樽・宝石・ガラスの待ちの写し(FR-15)。弾は写さない(やり直すと消える)。
func _save_state(cell: Vector2i) -> Dictionary:
	return {"cell": cell, "grid": grid.data.duplicate(), "chunks": chunks.save_state(), "enemies": enemies.map(_clone),
		"barrels": barrels.duplicate(true), "free_gems": free_gems.duplicate(true), "taken": gems_taken.duplicate(),
		"glass": _glass.duplicate(true)}


## 最後のチェックポイント(無ければ最初)の写しに戻す。自分は体力いっぱいでそこに立つ。
func _respawn() -> void:
	var st := _save
	grid.data = (st["grid"] as PackedByteArray).duplicate()
	chunks.load_state(st["chunks"])
	_fall_dirty = true
	enemies = st["enemies"].map(_clone)
	for e: Enemies.Enemy in enemies:
		e.tell = 0  # 予兆の途中で写した敵も、戻ったら予兆から出し直す(予兆の最短を守る)
		e.charging = false
	barrels = st["barrels"].duplicate(true).filter(func(b: Dictionary) -> bool: return not b["thrown"])  # 飛んでいる樽は弾と同じく消す
	free_gems = st["free_gems"].duplicate(true)
	gems_taken = st["taken"].duplicate()
	_glass = st["glass"].duplicate(true)
	shots = []
	player = Player.new()
	player.pos = _feet(st["cell"])
	hitstop_left = 0
	_buf_jump = false
	_buf_release = false
	_debug_hits.clear()
	_restart_hold = 0
	_down_ticks = 0
	_state = "play"
	_events.append({"type": "respawn", "checkpoint": cp_index})


## RefCounted の写し(スクリプトの変数を全部写す。敵は値の変数だけを持つ)。
static func _clone(o: Object) -> Object:
	var n: Object = o.get_script().new()
	for p: Dictionary in o.get_property_list():
		if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE:
			n.set(p["name"], o.get(p["name"]))
	return n


func snapshot() -> Dictionary:
	var cs: Array = []
	for c: Chunks.Chunk in chunks.list:
		var cells: Array = []
		for i in range(0, c.cells.size(), 4):
			cells.append([c.cells[i], c.cells[i + 1], c.cells[i + 2], Grid.dmg_of(c.cells[i + 3]), Grid.gem_of(c.cells[i + 3])])
		cs.append({"id": c.id, "cells": cells, "offset_y": c.off, "state": "warn" if c.state == Chunks.WARN else "fall", "warn_left": c.warn_left})
	var es: Array = []
	for e: Enemies.Enemy in enemies:
		es.append({"id": e.id, "kind": e.kind, "pos": e.pos, "facing": e.facing, "hp": e.hp, "tell": e.tell, "attached": e.attached,
			"charging": e.charging, "stun": e.stun, "under": e.under})
	var bs: Array = []
	for b: Dictionary in barrels:
		bs.append({"id": b["id"], "pos": b["pos"], "thrown": b["thrown"], "fuse": b["fuse"]})
	return {
		"player": {"pos": player.pos, "vel": player.vel, "facing": player.facing, "anim": player.anim(), "hp": player.hp,
			"charge": player.charge, "invuln": player.invuln},
		"chunks": cs, "enemies": es, "barrels": bs, "shots": shots.map(func(s: Dictionary) -> Vector2: return s["pos"]),
		"gems": free_gems.duplicate(true), "gems_left": gems_total - gems_taken.size(), "gems_total": gems_total,
		"checkpoints": checkpoints, "checkpoint": cp_index, "tick": tick, "hitstop_left": hitstop_left, "state": _state,
		"exit_open": not boss_alive(),
	}
