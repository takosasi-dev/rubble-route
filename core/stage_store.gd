# 面の読み込みと検査(仕様書 §9.7・§10)。json(物の位置)と png(1 px = 1 マス、色 = 材料。表は balance.TERRAIN_COLORS)。
# 読めない・知らない色・位置が地形の外・物の置き場所がおかしい・出口の周りが空でない時は {ok: false, error} を返す(読み込まない)。
# ファイルから読む時(load_stage)は、出口に行けるかの検査 §9.8 の 1 と 2(reach_check.gd)も通す。
extends RefCounted

const B := preload("res://core/balance.gd")
const Grid := preload("res://core/grid.gd")
const Reach := preload("res://core/reach_check.gd")
const Enemies := preload("res://core/enemy_kinds.gd")


## 面の json のパスから読む。返す物: {ok, error, stage}。stage = {id, w, h, cells: PackedByteArray(マス目の中身), player_start, exit,
## enemies, chunk_safe_x, barrels, gems_total, free_gems, checkpoints, par_seconds}
static func load_stage(json_path: String) -> Dictionary:
	if not FileAccess.file_exists(json_path):
		return _fail("面の json が無い: %s" % json_path)
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	if typeof(doc) != TYPE_DICTIONARY:
		return _fail("面の json を読めない: %s" % json_path)
	var png := json_path.get_base_dir().path_join(str(doc.get("terrain", "")))
	if not FileAccess.file_exists(png):
		return _fail("地形の png が無い: %s" % png)
	var img := Image.new()
	if img.load_png_from_buffer(FileAccess.get_file_as_bytes(png)) != OK:
		return _fail("地形の png を読めない: %s" % png)
	var r := from_image(doc, img)
	if not r["ok"]:
		return r
	var reach := check_reach(r["stage"])
	if reach != "":
		return _fail(reach)
	return r


## 出口に行けるかの検査(§9.8 の 1 と 2)。通れば空文字、通らなければ理由。
static func check_reach(stage: Dictionary) -> String:
	var g := Grid.new(stage["w"], stage["h"])
	g.data = stage["cells"]
	if not Reach.reachable(g, stage["player_start"], stage["exit"]):
		return "出口に届かない(§9.8 の 1)"
	var e := Reach.escapable(g, stage["player_start"], stage["exit"])
	if not e["ok"]:
		return "壊せないマスだけにすると、%s から出口へ戻れない(§9.8 の 2)" % e["stuck"]
	return ""


## json の中身と地形の画像から作る(テストは画像をコードで描いて渡す)。§9.8 の検査はしない(load_stage がする)。
static func from_image(doc: Dictionary, img: Image) -> Dictionary:
	if int(doc.get("version", 0)) != 1:
		return _fail("面の json の version が 1 でない")
	var w := img.get_width()
	var h := img.get_height()
	var cells := PackedByteArray()
	cells.resize(w * h * 2)
	for y in h:
		for x in w:
			var key := img.get_pixel(x, y).to_html(false).to_lower()
			if not B.TERRAIN_COLORS.has(key):
				return _fail("地形に表に無い色 #%s がある(%d, %d)" % [key, x, y])
			cells[(y * w + x) * 2] = B.TERRAIN_COLORS[key]
	var mat := func(c: Vector2i) -> int: return cells[(c.y * w + c.x) * 2]
	var stage := {"id": str(doc.get("id", "")), "w": w, "h": h, "cells": cells, "enemies": [], "barrels": [], "free_gems": [],
		"gems_total": 0, "checkpoints": [], "chunk_safe_x": [], "par_seconds": float(doc.get("grade", {}).get("par_seconds", 0))}
	for key: String in ["player_start", "exit"]:
		var v: Variant = doc.get(key)
		if not _is_cell(v):
			return _fail("%s が無い" % key)
		stage[key] = _cell(v)
		if not _inside(stage[key], w, h):
			return _fail("%s が地形の外" % key)
	for e: Variant in doc.get("enemies", []):
		if typeof(e) != TYPE_DICTIONARY or not _is_cell(e.get("cell")):
			return _fail("敵の形がおかしい: %s" % [e])
		var c := _cell(e["cell"])
		if not _inside(c, w, h):
			return _fail("敵が地形の外: %s" % c)
		if not str(e.get("kind", "")) in Enemies.KINDS:
			return _fail("知らない敵: %s" % e.get("kind", ""))
		if typeof(e.get("static", false)) != TYPE_BOOL:
			return _fail("敵の static は true か false: %s" % c)
		if mat.call(c) != Grid.EMPTY:
			return _fail("敵のマスが空でない: %s" % c)
		var en := {"kind": str(e["kind"]), "cell": c, "static": e.get("static", false)}
		if en["kind"] == "turret":
			var f := int(e.get("facing", 0))
			if f != 1 and f != -1:
				return _fail("turret の facing は 1(右へ撃つ)か -1(左へ撃つ): %s" % c)
			var wall := c - Vector2i(f, 0)
			if not _inside(wall, w, h) or mat.call(wall) == Grid.EMPTY:
				return _fail("turret の付く壁(撃つ向きの反対の隣)が無い: %s" % c)
			en["facing"] = f
		stage["enemies"].append(en)
	# 塊に当たっても体力が減らない列(仕様書 §1 の区間 2)。[[左の列, 右の列], ...]
	for r: Variant in doc.get("chunk_safe_x", []):
		if typeof(r) != TYPE_ARRAY or r.size() != 2 or int(r[0]) < 0 or int(r[0]) > int(r[1]) or int(r[1]) >= w:
			return _fail("chunk_safe_x の範囲がおかしい: %s" % [r])
		stage["chunk_safe_x"].append(Vector2i(int(r[0]), int(r[1])))
	for v: Variant in doc.get("barrels", []):
		if not _is_cell(v) or not _inside(_cell(v), w, h) or mat.call(_cell(v)) != Grid.EMPTY:
			return _fail("樽のマスが地形の外か空でない: %s" % [v])
		stage["barrels"].append(_cell(v))
	var ids := {}
	for gm: Variant in doc.get("gems", []):
		if typeof(gm) != TYPE_DICTIONARY or not _is_cell(gm.get("cell")):
			return _fail("宝石の形がおかしい: %s" % [gm])
		var id := int(gm.get("id", 0))
		var c := _cell(gm["cell"])
		if id < 1 or id > Grid.GEM_MAX or ids.has(id):
			return _fail("宝石の id は 1〜%d で重ならない: %s" % [Grid.GEM_MAX, id])
		ids[id] = true
		if not _inside(c, w, h):
			return _fail("宝石が地形の外: %s" % c)
		if gm.get("buried", false):
			if not Grid.breakable(mat.call(c)):
				return _fail("埋まった宝石のマスが壊せる材料でない: %s" % c)
			cells[(c.y * w + c.x) * 2 + 1] = Grid.pack(0, id)
		else:
			if mat.call(c) != Grid.EMPTY:
				return _fail("埋まっていない宝石のマスが空でない: %s" % c)
			stage["free_gems"].append({"id": id, "cell": c})
	stage["gems_total"] = ids.size()
	for v: Variant in doc.get("checkpoints", []):
		var c := _cell(v) if _is_cell(v) else Vector2i(-1, -1)
		if not _inside(c, w, h) or c.y < 1 or mat.call(c) != Grid.EMPTY or mat.call(c - Vector2i(0, 1)) != Grid.EMPTY:
			return _fail("チェックポイントのマス(と上)が空でない: %s" % [v])
		stage["checkpoints"].append(c)
	var s: Vector2i = stage["player_start"]
	if mat.call(s) != 0 or s.y < 1 or mat.call(s - Vector2i(0, 1)) != 0:
		return _fail("スタートのマス(と上)が空でない")
	var z := exit_zone(stage["exit"])
	for y in range(z.position.y, z.end.y):
		for x in range(z.position.x, z.end.x):
			if not _inside(Vector2i(x, y), w, h) or cells[(y * w + x) * 2] != 0:
				return _fail("出口の周り(3×4)が空でない: (%d, %d)" % [x, y])
	stage["cells"] = cells  # 宝石の番号を書いた後の物(PackedByteArray は値で渡ることがあるので最後に入れ直す)
	return {"ok": true, "error": "", "stage": stage}


## 出口の周り(D-6・INV-6): 出口のマスを下の真ん中にした 横 3 × 縦 4。
static func exit_zone(exit: Vector2i) -> Rect2i:
	return Rect2i(exit.x - 1, exit.y - 3, 3, 4)


static func _is_cell(v: Variant) -> bool:
	return typeof(v) == TYPE_ARRAY and v.size() == 2


static func _cell(v: Variant) -> Vector2i:
	return Vector2i(int(v[0]), int(v[1]))


static func _inside(c: Vector2i, w: int, h: int) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h


static func _fail(msg: String) -> Dictionary:
	return {"ok": false, "error": msg, "stage": {}}
