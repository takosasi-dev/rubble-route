# 出口に行けるかの簡易な検査(仕様書 §9.8 の 1)。壊せるマスを全部空にした地形で、スタートから出口まで歩きと跳び(JUMP_CELLS)で届くか。
# 立てる所 = そのマスと上のマスが空き、下が壊せないマス。跳ぶ = その列を最大 JUMP_CELLS 上がり、途中の高さから隣の列へ 1 マス出て落ちる。
# Phase 1 は fuzz の AC-7 に使う。§9.8 の 2 と tools/check_stages.gd は Phase 2。
extends RefCounted

const B := preload("res://core/balance.gd")
const Grid := preload("res://core/grid.gd")


static func reachable(grid: Grid, start: Vector2i, exit: Vector2i) -> bool:
	var s := start
	while _free(grid, s.x, s.y + 1):
		s.y += 1  # 宙に置かれたスタートは、まず落ちる
	var seen := {s: true}
	var queue: Array = [s]
	while not queue.is_empty():
		var p: Vector2i = queue.pop_front()
		if p == exit:
			return true
		for hgt in range(0, B.JUMP_CELLS + 1):
			if not _free(grid, p.x, p.y - hgt) or not _free(grid, p.x, p.y - hgt - 1):
				break
			for dx: int in [-1, 1]:
				var nx := p.x + dx
				var ny := p.y - hgt
				if not _free(grid, nx, ny) or not _free(grid, nx, ny - 1):
					continue
				while _free(grid, nx, ny + 1):
					ny += 1
				var n := Vector2i(nx, ny)
				if not seen.has(n):
					seen[n] = true
					queue.append(n)
	return false


## 壊せるマスは空として見る。外は詰まっている。
static func _free(grid: Grid, x: int, y: int) -> bool:
	return grid.inside(x, y) and not Grid.anchor(grid.mat(x, y))
