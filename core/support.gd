# 支えの判定(仕様書 D-2・D-3・§9.5)。始点から幅優先で壊せるマスをたどり、金属か岩盤に接したら「支えあり」。
# 1 回の探索は FLOOD_LIMIT マスまで(INV-4)。超えたら「支えあり」。同じ呼び出しの中で先に調べた所に届いたら、その答えを継ぐ。
# 揺れている塊のマスはマス目に無いので、たどらない(支えにもならない)。
extends RefCounted

const B := preload("res://core/balance.gd")
const Grid := preload("res://core/grid.gd")

var max_visited := 0  # これまでの 1 回の探索の最大(INV-4 をテストが読む)
var _visit := PackedInt32Array()
var _gen := 0


## starts(Vector2i の列)から調べ、支えの無い塊を返す。塊 = マスの添字(y * w + x)の PackedInt32Array。見つけた順。
func find_unsupported(grid: Grid, starts: Array) -> Array:
	if _visit.size() != grid.w * grid.h:
		_visit = PackedInt32Array()
		_visit.resize(grid.w * grid.h)
		_gen = 0
	var base := _gen
	var found: Array = []
	var w := grid.w
	for s: Vector2i in starts:
		if not grid.inside(s.x, s.y) or not Grid.breakable(grid.mat(s.x, s.y)):
			continue
		var start := s.y * w + s.x
		if _visit[start] > base:
			continue  # この呼び出しで答えが出ている
		_gen += 1
		var id := _gen
		var queue := PackedInt32Array([start])
		_visit[start] = id
		var head := 0
		var supported := false
		while head < queue.size() and not supported:
			var c := queue[head]
			head += 1
			var cx := c % w
			var cy := c / w
			for k in 4:
				var nx := cx + (1 if k == 0 else (-1 if k == 1 else 0))
				var ny := cy + (1 if k == 2 else (-1 if k == 3 else 0))
				var m := grid.mat(nx, ny)  # 外は岩盤
				if Grid.anchor(m):
					supported = true
					break
				if m == Grid.EMPTY:
					continue
				var n := ny * w + nx
				var v := _visit[n]
				if v == id:
					continue
				if v > base:
					supported = true  # 先に調べた所: 支えなしならそこから全部たどれていて、ここに来ない。来たのは支えありの方
					break
				if queue.size() >= B.FLOOD_LIMIT:
					supported = true  # D-3: 上限を超える塊は支えありとして扱う
					break
				_visit[n] = id
				queue.append(n)
		max_visited = maxi(max_visited, queue.size())
		if not supported:
			found.append(queue)
	return found
