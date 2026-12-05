# 出口に行けるかの簡易な検査(仕様書 §9.8)。面を読み込む時(stage_store.load_stage)・tools/check_stages.gd・fuzz の AC-7 が呼ぶ。
# 1: 壊せるマスを全部空にした地形で、スタートから出口まで届く。2: 壊せないマスだけの地形で、スタートから届く全部の位置から出口へ届く。
# 位置 = 立てる所(そのマスと上が空き、下が壊せないマス)。動き = その列を最大 JUMP_CELLS 上がり、途中の高さから隣の列へ 1 マス出て落ちる。
extends RefCounted

const B := preload("res://core/balance.gd")
const Grid := preload("res://core/grid.gd")


## §9.8 の 1。
static func reachable(grid: Grid, start: Vector2i, exit: Vector2i) -> bool:
	return _forward(grid, start)["seen"].has(exit)


## §9.8 の 2。返す物: {ok, stuck: 出口へ戻れない位置(ok なら (-1, -1))}。出口に届かない時も ok は偽(stuck はスタート)。
static func escapable(grid: Grid, start: Vector2i, exit: Vector2i) -> Dictionary:
	var f := _forward(grid, start)
	var seen: Dictionary = f["seen"]
	if not seen.has(exit):
		return {"ok": false, "stuck": _fall(grid, start)}
	var rev: Dictionary = f["rev"]
	var can := {exit: true}
	var queue: Array = [exit]
	while not queue.is_empty():
		var p: Vector2i = queue.pop_front()
		for q: Vector2i in rev.get(p, []):
			if not can.has(q):
				can[q] = true
				queue.append(q)
	for p: Vector2i in seen:
		if not can.has(p):
			return {"ok": false, "stuck": p}
	return {"ok": true, "stuck": Vector2i(-1, -1)}


## スタートから届く位置(seen)と、逆向きの辺(rev: 行き先 → 来た所の列)。
static func _forward(grid: Grid, start: Vector2i) -> Dictionary:
	var s := _fall(grid, start)  # 宙に置かれたスタートは、まず落ちる
	var seen := {s: true}
	var rev := {}
	var queue: Array = [s]
	while not queue.is_empty():
		var p: Vector2i = queue.pop_front()
		for n: Vector2i in _moves(grid, p):
			if not rev.has(n):
				rev[n] = []
			rev[n].append(p)
			if not seen.has(n):
				seen[n] = true
				queue.append(n)
	return {"seen": seen, "rev": rev}


static func _moves(grid: Grid, p: Vector2i) -> Array:
	var out: Array = []
	for hgt in range(0, B.JUMP_CELLS + 1):
		if not _free(grid, p.x, p.y - hgt) or not _free(grid, p.x, p.y - hgt - 1):
			break
		for dx: int in [-1, 1]:
			var nx := p.x + dx
			var ny := p.y - hgt
			if not _free(grid, nx, ny) or not _free(grid, nx, ny - 1):
				continue
			out.append(_fall(grid, Vector2i(nx, ny)))
	return out


static func _fall(grid: Grid, p: Vector2i) -> Vector2i:
	var q := p
	while _free(grid, q.x, q.y + 1):
		q.y += 1
	return q


## 壊せるマスは空として見る。外は詰まっている。
static func _free(grid: Grid, x: int, y: int) -> bool:
	return grid.inside(x, y) and not Grid.anchor(grid.mat(x, y))
