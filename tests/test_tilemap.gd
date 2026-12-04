# TileMapLayer の確かめ(仕様書 §4 の 4・§8.1): コードで組んだ TileSet で 400×36 を埋め、1 マスずつ書き換えて読み返す。ツリーの外と中の両方で。
# 時間は印字するだけで、しきい値で落とさない(窓なしは描画がダミーなので、描き直しの重さと見た目はここでは測れない)。
extends "res://tests/suite.gd"

const StageView := preload("res://ui/stage_view.gd")
const Rng := preload("res://core/rng.gd")
const W := 400  # 仕様書 §4 の 2: 1 面のマス目の上限
const H := 36


func _fill(layer: StageView) -> void:
	for y in H:
		for x in W:
			layer.show_cell(Vector2i(x, y), 1 + (x + y) % 6)


func test_rewrite_one_cell_out_and_in_tree() -> bool:
	var root := (Engine.get_main_loop() as SceneTree).root
	for in_tree: bool in [false, true]:
		var where := "ツリーの中" if in_tree else "ツリーの外"
		var layer: StageView = StageView.new()
		if in_tree:
			root.add_child(layer)
		_fill(layer)
		eq(layer.get_used_cells().size(), W * H, "%s: 埋めたマスの数" % where)
		var c := Vector2i(123, 17)
		layer.show_cell(c, 2)
		eq(layer.shown_mat(c), 2, "%s: 材料を変えた" % where)
		eq(layer.get_cell_atlas_coords(c), Vector2i(1, 0), "%s: 無傷の絵" % where)
		layer.show_cell(c, 2, 1)
		eq(layer.get_cell_atlas_coords(c), Vector2i(1, 1), "%s: 同じ材料で傷の段だけ変えた" % where)
		layer.show_cell(c, 0)
		eq(layer.get_cell_source_id(c), -1, "%s: 消した" % where)
		eq(layer.get_used_cells().size(), W * H - 1, "%s: 消した後のマスの数" % where)
		eq(layer.shown_mat(Vector2i(124, 17)), 1 + (124 + 17) % 6, "%s: 隣は変わらない" % where)
		if in_tree:
			layer.update_internals()
			eq(layer.get_cell_source_id(c), -1, "update_internals の後も消えたまま")
			eq(layer.shown_mat(Vector2i(124, 17)), 1 + (124 + 17) % 6, "update_internals の後も隣は同じ")
		layer.free()
	return true


func test_rewrite_timing() -> bool:
	var layer: StageView = StageView.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(layer)
	var t0 := Time.get_ticks_usec()
	_fill(layer)
	layer.update_internals()
	var fill_us := Time.get_ticks_usec() - t0
	var rng := Rng.new(1)
	var times: Array[int] = []
	for i in 1000:
		var cell := Vector2i(rng.range_int(W), rng.range_int(H))
		var mat := rng.range_int(7)
		var t := Time.get_ticks_usec()
		layer.show_cell(cell, mat, rng.range_int(2))
		layer.update_internals()
		times.append(Time.get_ticks_usec() - t)
		if layer.shown_mat(cell) != mat:
			errors.append("読み返しが違う: %s" % cell)
			break
	times.sort()
	print("TILEMAP 400x36 を埋めて update_internals: %.1f ms / 1 マス書き換え+update_internals を 1000 回: 中央 %d us、最大 %d us(窓なし・描画はダミー)"
		% [fill_us / 1000.0, times[times.size() / 2], times[-1]])
	eq(times.size(), 1000, "1000 回書き換えた")
	layer.free()
	return true
