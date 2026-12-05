# でたらめに壊す試験の本体(仕様書 §9.12)。種を受け取り、壊せるマス(か揺れている塊のマス)を N 回選んで debug_hit で叩き(3 割は溜め)、
# 1 回ごとに world.step() を 1 回呼んで時間を測る。最後に塊が無くなるまで進め、INV-3〜6(AC-8)・AC-7・§10 の着地の数え直し・壊せるマスの数の釣り合いを見る。
# 400 × 36 の試しの地形(R-2)もここで作る。test_fuzz.gd(1-1、種 1〜100)と slow_fuzz.gd(400 × 36、1000 回)が呼ぶ。
extends RefCounted

const B := preload("res://core/balance.gd")
const Grid := preload("res://core/grid.gd")
const World := preload("res://core/world.gd")
const Rng := preload("res://core/rng.gd")
const Support := preload("res://core/support.gd")
const StageStore := preload("res://core/stage_store.gd")
const Reach := preload("res://core/reach_check.gd")

const IDLE := {"x": 0, "up": false, "down": false, "jump": false, "smash": false}
const SETTLE_TICKS := 3000
const ENEMIES := 60  # 400 × 36 の試しの地形に置こうとする敵の数(Phase 2。6 種を順に)。空いていないマスは飛ばすので、実際は敵 15〜31・樽 10〜16
const BARRELS := 40


## 返す物: {errors: [文], step_us: 叩いた tick の step の時間(µs), all_us: 全部の step, max_flood, events, slow: 遅かった 5 つ [µs, 何回目, events の数, 塊の数]}
static func run(stage: Dictionary, seed_value: int, hits: int) -> Dictionary:
	var w := World.new(stage, seed_value)
	var rng := Rng.new(seed_value * 7919 + 1)
	var anchors := [w.grid.count(Grid.METAL), w.grid.count(Grid.BEDROCK)]
	var breakable0 := _breakable(w.grid)
	var times := PackedInt64Array()
	var log: Array = []
	var errors: Array = []
	var all_times := PackedInt64Array()  # ヒットストップ明けを待つ間の step も含めた全部
	var slow: Array = []  # 遅かった step の中身(調べる用)
	for i in hits:
		while w.hitstop_left > 0:
			var th := Time.get_ticks_usec()
			w.step(IDLE)
			all_times.append(Time.get_ticks_usec() - th)
			_collect(w, log)
		var cell := _pick(w, rng)
		w.debug_hit(cell, rng.range_int(10) < 3)
		var n0 := log.size()
		var t0 := Time.get_ticks_usec()
		w.step(IDLE)
		var dt := Time.get_ticks_usec() - t0
		times.append(dt)
		all_times.append(dt)
		_collect(w, log)
		slow.append([dt, i, log.size() - n0, w.chunks.list.size()])
	var settle := 0
	while (not w.chunks.list.is_empty() or w.hitstop_left > 0) and settle < SETTLE_TICKS:
		w.step(IDLE)
		_collect(w, log)
		settle += 1
	if not w.chunks.list.is_empty():
		errors.append("種 %d: %d tick 進めても塊が残る" % [seed_value, SETTLE_TICKS])
	if [w.grid.count(Grid.METAL), w.grid.count(Grid.BEDROCK)] != anchors:
		errors.append("種 %d: 金属・岩盤の数が変わった(INV-3)" % seed_value)
	if w.support.max_visited > B.FLOOD_LIMIT:
		errors.append("種 %d: 探索が %d マス(INV-4)" % [seed_value, w.support.max_visited])
	var warned := {}
	for e: Dictionary in log:
		if e["type"] == "chunk_warn":
			warned[e["id"]] = e["tick"]
		elif e["type"] == "chunk_fall":
			if not warned.has(e["id"]) or e["tick"] - warned[e["id"]] < B.COLLAPSE_WARN_TICKS:
				errors.append("種 %d: 塊 %d が揺れずに落ちた(INV-5)" % [seed_value, e["id"]])
	var z := w.zone
	for y in range(z.position.y, z.end.y):
		for x in range(z.position.x, z.end.x):
			if w.grid.mat(x, y) != Grid.EMPTY:
				errors.append("種 %d: 出口の周り (%d, %d) が埋まった(INV-6)" % [seed_value, x, y])
	if not Reach.reachable(w.grid, stage["player_start"], stage["exit"]):
		errors.append("種 %d: 壊せるマスを空にして出口に届かない(AC-7)" % seed_value)
	var broken := log.filter(func(e: Dictionary) -> bool: return e["type"] == "tile_broken").size()
	var refilled := 0  # ボスがぶつかって戻した吊り岩のマス(マスを足す道はこれだけ)
	for e: Dictionary in log:
		if e["type"] == "refill":
			refilled += int(e["count"])
	if w.chunks.list.is_empty() and _breakable(w.grid) + broken != breakable0 + refilled:
		errors.append("種 %d: 壊せるマスの数が合わない(始め %d + 戻した %d、終わり %d + 壊れた %d)。着地・まとめ・戻しで上書きか消え" % [seed_value, breakable0, refilled, _breakable(w.grid), broken])
	if log.any(func(e: Dictionary) -> bool: return e["type"] == "respawn"):
		errors.append("種 %d: 巻き戻しが起きた(fuzz では倒れないはず)" % seed_value)
	if w.chunks.landed_unsupported > 0:
		errors.append("種 %d: 着地の後に支えなし %d 回(§10)" % [seed_value, w.chunks.landed_unsupported])
	slow.sort()
	return {"errors": errors, "step_us": times, "all_us": all_times, "max_flood": w.support.max_visited, "events": log, "slow": slow.slice(-5)}


static func _breakable(g: Grid) -> int:
	return g.count(Grid.DIRT) + g.count(Grid.BRICK) + g.count(Grid.STONE) + g.count(Grid.GLASS)


## events を集める。自分は倒れないようにしておく(倒れて巻き戻ると、壊したマスの数の釣り合いを見られない)。
static func _collect(w: World, log: Array) -> void:
	w.player.hp = B.PLAYER_HP
	for e: Dictionary in w.events():
		e["tick"] = w.tick
		log.append(e)


## 壊せるマスか揺れている塊のマスを選ぶ(10 回で見つからなければ最後に選んだマス)。
static func _pick(w: World, rng: Rng) -> Vector2i:
	var c := Vector2i.ZERO
	for i in 10:
		c = Vector2i(1 + rng.range_int(w.grid.w - 2), 1 + rng.range_int(w.grid.h - 2))
		if Grid.breakable(w.grid.mat(c.x, c.y)) or w.chunks.occ_at(c.x, c.y) > 0:
			break
	return c


## R-2 の試しの地形: 400 × 36。外周と床(3 段)は岩盤、中は 65% を材料で埋める(金属は metal_pct %、床の上 4 段には置かない)。
## 支えの無い塊は最初に空にする。スタート (2, 32)、出口 (396, 32)。Phase 2 から敵と樽も置く(重さを Phase 2 の物込みで測る)。
static func big_stage(seed_value: int, metal_pct: int = 4) -> Dictionary:
	var w := 400
	var h := 36
	var g := Grid.new(w, h)
	var rng := Rng.new(seed_value)
	for y in h:
		for x in w:
			var m := Grid.EMPTY
			if x == 0 or y == 0 or x == w - 1 or y >= h - 3:
				m = Grid.BEDROCK
			elif rng.range_int(100) < 65:
				var r := rng.range_int(100)
				m = Grid.METAL if r < metal_pct else (Grid.DIRT if r < 40 else (Grid.BRICK if r < 65 else (Grid.STONE if r < 80 else Grid.GLASS)))
				if m == Grid.METAL and y >= h - 7:
					m = Grid.DIRT
			g.set_cell(x, y, m)
	var start := Vector2i(2, h - 4)
	var exit := Vector2i(w - 4, h - 4)
	var zone := StageStore.exit_zone(exit)
	for y in range(zone.position.y - 1, zone.end.y):
		for x in range(zone.position.x - 1, zone.end.x + 1):
			var inside := zone.has_point(Vector2i(x, y))
			g.set_cell(x, y, Grid.EMPTY if inside else Grid.BEDROCK)  # 出口の周りは空、屋根と左右は岩盤(D-6)
	g.set_cell(zone.position.x - 1, exit.y, Grid.EMPTY)  # 入り口
	g.set_cell(zone.position.x - 1, exit.y - 1, Grid.EMPTY)
	g.set_cell(start.x, start.y, Grid.EMPTY)
	g.set_cell(start.x, start.y - 1, Grid.EMPTY)
	var starts: Array = []
	for y in h:
		for x in w:
			if Grid.breakable(g.mat(x, y)):
				starts.append(Vector2i(x, y))
	for idx: PackedInt32Array in Support.new().find_unsupported(g, starts):
		for i in idx:
			g.set_cell(i % w, i / w, Grid.EMPTY)
	# Phase 2 の物: 敵 6 種を ENEMIES 体・樽を BARRELS 個、空いたマスに置く(ガラスは上の材料に 15% 入っている)
	var enemies: Array = []
	var barrels: Array = []
	var kinds := ["walker", "digger", "bat", "turret", "armored", "bomber"]
	for k in ENEMIES + BARRELS:
		var c := Vector2i(1 + rng.range_int(w - 2), 1 + rng.range_int(h - 5))
		if g.mat(c.x, c.y) != Grid.EMPTY or zone.has_point(c):
			continue
		if k >= ENEMIES:
			barrels.append(c)
			continue
		var e := {"kind": kinds[k % kinds.size()], "cell": c}
		if e["kind"] == "turret":
			var f := 1 if g.mat(c.x - 1, c.y) != Grid.EMPTY else (-1 if g.mat(c.x + 1, c.y) != Grid.EMPTY else 0)
			if f == 0:
				e["kind"] = "walker"
			else:
				e["facing"] = f
		enemies.append(e)
	return {"id": "fuzz-400x36", "w": w, "h": h, "cells": g.data, "player_start": start, "exit": exit, "enemies": enemies, "barrels": barrels}


## 並べた時間の中央と最大(µs)。
static func median_max(times: PackedInt64Array) -> Array:
	var s := Array(times)
	s.sort()
	return [s[s.size() / 2], s[-1]]
