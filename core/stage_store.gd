# 面の読み込みと検査(仕様書 §9.7・§10)。json(物の位置)と png(1 px = 1 マス、色 = 材料。表は balance.TERRAIN_COLORS)。
# 読めない・知らない色・位置が地形の外・出口の周りが空でない時は {ok: false, error} を返す(読み込まない)。
# 出口に行けるかの検査(§9.8)は reach_check.gd。Phase 1 は 1 だけ(2 と tools/check_stages.gd は Phase 2)。
extends RefCounted

const B := preload("res://core/balance.gd")


## 面の json のパスから読む。返す物: {ok, error, stage}。stage = {id, w, h, cells: PackedByteArray(マス目の中身), player_start, exit, enemies}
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
	return from_image(doc, img)


## json の中身と地形の画像から作る(テストは画像をコードで描いて渡す)。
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
	var stage := {"id": str(doc.get("id", "")), "w": w, "h": h, "cells": cells, "enemies": []}
	for key: String in ["player_start", "exit"]:
		var v: Variant = doc.get(key)
		if typeof(v) != TYPE_ARRAY or v.size() != 2:
			return _fail("%s が無い" % key)
		stage[key] = Vector2i(int(v[0]), int(v[1]))
		if not _inside(stage[key], w, h):
			return _fail("%s が地形の外" % key)
	for e: Variant in doc.get("enemies", []):
		var c := Vector2i(int(e["cell"][0]), int(e["cell"][1]))
		if not _inside(c, w, h):
			return _fail("敵が地形の外: %s" % c)
		stage["enemies"].append({"kind": str(e["kind"]), "cell": c})
	var s: Vector2i = stage["player_start"]
	if cells[(s.y * w + s.x) * 2] != 0 or s.y < 1 or cells[((s.y - 1) * w + s.x) * 2] != 0:
		return _fail("スタートのマス(と上)が空でない")
	var z := exit_zone(stage["exit"])
	for y in range(z.position.y, z.end.y):
		for x in range(z.position.x, z.end.x):
			if not _inside(Vector2i(x, y), w, h) or cells[(y * w + x) * 2] != 0:
				return _fail("出口の周り(3×4)が空でない: (%d, %d)" % [x, y])
	return {"ok": true, "error": "", "stage": stage}


## 出口の周り(D-6・INV-6): 出口のマスを下の真ん中にした 横 3 × 縦 4。
static func exit_zone(exit: Vector2i) -> Rect2i:
	return Rect2i(exit.x - 1, exit.y - 3, 3, 4)


static func _inside(c: Vector2i, w: int, h: int) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h


static func _fail(msg: String) -> Dictionary:
	return {"ok": false, "error": msg, "stage": {}}
