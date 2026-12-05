# 面の読み込みと検査(仕様書 §9.7・§10)。json(物の位置)と png(1 px = 1 マス、色 = 材料。表は balance.TERRAIN_COLORS)。
# 読めない・知らない色・位置が地形の外・物の置き場所がおかしい・出口の周りが空でない時は {ok: false, error} を返す(読み込まない)。
# ファイルから読む時(load_stage)は、面の作りの決まり(R-2: 大きさ・敵と樽の数・支えの金属)と出口に行けるかの検査 §9.8 の 1 と 2 も通す。
extends RefCounted

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const Grid := preload("res://core/grid.gd")
const Reach := preload("res://core/reach_check.gd")
const Enemies := preload("res://core/enemy_kinds.gd")


const AREAS := "res://data/stages/areas.json"


## 区域と面の並び(data/stages/areas.json)。返す物: [{id: 区域の番号, stages: [{id: "1-1", path: res:// の json, boss: bool}]}]。読めなければ空。
static func areas() -> Array:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(AREAS)) if FileAccess.file_exists(AREAS) else null
	if typeof(doc) != TYPE_DICTIONARY or int(doc.get("version", 0)) != 1:
		return []
	var out: Array = []
	for a: Dictionary in doc.get("areas", []):
		var st: Array = []
		for s: Dictionary in a.get("stages", []):
			st.append({"id": str(s["id"]), "path": AREAS.get_base_dir().path_join(str(s["path"])), "boss": bool(s.get("boss", false))})
		out.append({"id": int(a["id"]), "stages": st})
	return out


## 面の json のパスから読む。返す物: {ok, error, stage}。stage = {id, w, h, cells: PackedByteArray(マス目の中身), player_start, exit,
## enemies, chunk_safe_x, barrels, gems_total, free_gems, checkpoints, par_seconds, refill: [Rect2i](ボスの面の吊り岩を戻す範囲)}
static func load_stage(json_path: String) -> Dictionary:
	if not FileAccess.file_exists(json_path):
		return _fail(S.ERR_NO_JSON % json_path)
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	if typeof(doc) != TYPE_DICTIONARY:
		return _fail(S.ERR_BAD_JSON % json_path)
	var png := json_path.get_base_dir().path_join(str(doc.get("terrain", "")))
	if not FileAccess.file_exists(png):
		return _fail(S.ERR_NO_PNG % png)
	var img := Image.new()
	if img.load_png_from_buffer(FileAccess.get_file_as_bytes(png)) != OK:
		return _fail(S.ERR_BAD_PNG % png)
	var r := from_image(doc, img)
	if not r["ok"]:
		return r
	var rule := check_rules(r["stage"])
	if rule != "":
		return _fail(rule)
	var reach := check_reach(r["stage"])
	if reach != "":
		return _fail(reach)
	return r


## 面の作りの決まり(R-2 の判断「面の作りで避ける」、2026-12-05): 大きさ(§4 の 2)・敵と樽の数・支えの金属。通れば空文字。
## 支えの金属: どの壊せるマスからも、壊せるマスを伝って SUPPORT_MAX_STEPS 歩以内に金属か岩盤がある(金属の無い大きな面を作らない)。
static func check_rules(stage: Dictionary) -> String:
	if stage["w"] > B.STAGE_MAX_W or stage["h"] > B.STAGE_MAX_H:
		return S.ERR_STAGE_SIZE % [stage["w"], stage["h"], B.STAGE_MAX_W, B.STAGE_MAX_H]
	if stage["enemies"].size() > B.STAGE_MAX_ENEMIES:
		return S.ERR_ENEMY_COUNT % [stage["enemies"].size(), B.STAGE_MAX_ENEMIES]
	if stage["barrels"].size() > B.STAGE_MAX_BARRELS:
		return S.ERR_BARREL_COUNT % [stage["barrels"].size(), B.STAGE_MAX_BARRELS]
	var far := support_steps(stage)
	if far["steps"] > B.SUPPORT_MAX_STEPS:
		return S.ERR_SUPPORT_FAR % [far["cell"], far["steps"], B.SUPPORT_MAX_STEPS]
	return ""


## 壊せるマスから、壊せるマスを伝って金属か岩盤に着くまでの歩数の最大と、そのマス。どこにも着かないマスは歩数 NO_SUPPORT。
const NO_SUPPORT := 1 << 20


static func support_steps(stage: Dictionary) -> Dictionary:
	var w: int = stage["w"]
	var h: int = stage["h"]
	var cells: PackedByteArray = stage["cells"]
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(-1)
	var queue := PackedInt32Array()
	for i in w * h:
		if Grid.anchor(cells[i * 2]):
			dist[i] = 0
			queue.append(i)
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var x := i % w
		var y := i / w
		for n: int in [i - w if y > 0 else -1, i + w if y < h - 1 else -1, i - 1 if x > 0 else -1, i + 1 if x < w - 1 else -1]:
			if n >= 0 and dist[n] < 0 and Grid.breakable(cells[n * 2]):
				dist[n] = dist[i] + 1
				queue.append(n)
	var out := {"steps": 0, "cell": Vector2i(-1, -1)}
	for i in w * h:
		if Grid.breakable(cells[i * 2]):
			var d := dist[i] if dist[i] >= 0 else NO_SUPPORT
			if d > out["steps"]:
				out = {"steps": d, "cell": Vector2i(i % w, i / w)}
	return out


## 出口に行けるかの検査(§9.8 の 1 と 2)。通れば空文字、通らなければ理由。
static func check_reach(stage: Dictionary) -> String:
	var g := Grid.new(stage["w"], stage["h"])
	g.data = stage["cells"]
	if not Reach.reachable(g, stage["player_start"], stage["exit"]):
		return S.ERR_REACH_1
	var e := Reach.escapable(g, stage["player_start"], stage["exit"])
	if not e["ok"]:
		return S.ERR_REACH_2 % e["stuck"]
	return ""


## json の中身と地形の画像から作る(テストは画像をコードで描いて渡す)。§9.8 の検査と面の作りの決まりは見ない(load_stage が見る)。
static func from_image(doc: Dictionary, img: Image) -> Dictionary:
	if int(doc.get("version", 0)) != 1:
		return _fail(S.ERR_VERSION)
	var w := img.get_width()
	var h := img.get_height()
	var cells := PackedByteArray()
	cells.resize(w * h * 2)
	for y in h:
		for x in w:
			var key := img.get_pixel(x, y).to_html(false).to_lower()
			if not B.TERRAIN_COLORS.has(key):
				return _fail(S.ERR_COLOR % [key, x, y])
			cells[(y * w + x) * 2] = B.TERRAIN_COLORS[key]
	var mat := func(c: Vector2i) -> int: return cells[(c.y * w + c.x) * 2]
	var stage := {"id": str(doc.get("id", "")), "w": w, "h": h, "cells": cells, "enemies": [], "barrels": [], "free_gems": [],
		"gems_total": 0, "checkpoints": [], "chunk_safe_x": [], "refill": [], "par_seconds": float(doc.get("grade", {}).get("par_seconds", 0))}
	for key: String in ["player_start", "exit"]:
		var v: Variant = doc.get(key)
		if not _is_cell(v):
			return _fail(S.ERR_NO_KEY % key)
		stage[key] = _cell(v)
		if not _inside(stage[key], w, h):
			return _fail(S.ERR_KEY_OUTSIDE % key)
	for e: Variant in doc.get("enemies", []):
		if typeof(e) != TYPE_DICTIONARY or not _is_cell(e.get("cell")):
			return _fail(S.ERR_ENEMY_SHAPE % [e])
		var c := _cell(e["cell"])
		if not _inside(c, w, h):
			return _fail(S.ERR_ENEMY_OUTSIDE % c)
		if not str(e.get("kind", "")) in Enemies.KINDS:
			return _fail(S.ERR_ENEMY_KIND % e.get("kind", ""))
		if typeof(e.get("static", false)) != TYPE_BOOL:
			return _fail(S.ERR_ENEMY_STATIC % c)
		if mat.call(c) != Grid.EMPTY:
			return _fail(S.ERR_ENEMY_CELL % c)
		var en := {"kind": str(e["kind"]), "cell": c, "static": e.get("static", false)}
		if en["kind"] == "turret":
			var f := int(e.get("facing", 0))
			if f != 1 and f != -1:
				return _fail(S.ERR_TURRET_FACING % c)
			var wall := c - Vector2i(f, 0)
			if not _inside(wall, w, h) or mat.call(wall) == Grid.EMPTY:
				return _fail(S.ERR_TURRET_WALL % c)
			en["facing"] = f
		stage["enemies"].append(en)
	# 塊に当たっても体力が減らない列(仕様書 §1 の区間 2)。[[左の列, 右の列], ...]
	for r: Variant in doc.get("chunk_safe_x", []):
		if typeof(r) != TYPE_ARRAY or r.size() != 2 or int(r[0]) < 0 or int(r[0]) > int(r[1]) or int(r[1]) >= w:
			return _fail(S.ERR_SAFE_X % [r])
		stage["chunk_safe_x"].append(Vector2i(int(r[0]), int(r[1])))
	# ボスがぶつかった時に最初の地形へ戻す範囲(吊り岩の補充)。[[左, 上, 右, 下], ...](両端を含む)
	for r: Variant in doc.get("refill", []):
		if typeof(r) != TYPE_ARRAY or r.size() != 4 or int(r[0]) > int(r[2]) or int(r[1]) > int(r[3]) 				or not _inside(Vector2i(int(r[0]), int(r[1])), w, h) or not _inside(Vector2i(int(r[2]), int(r[3])), w, h):
			return _fail(S.ERR_REFILL % [r])
		stage["refill"].append(Rect2i(int(r[0]), int(r[1]), int(r[2]) - int(r[0]) + 1, int(r[3]) - int(r[1]) + 1))
	for v: Variant in doc.get("barrels", []):
		if not _is_cell(v) or not _inside(_cell(v), w, h) or mat.call(_cell(v)) != Grid.EMPTY:
			return _fail(S.ERR_BARREL_CELL % [v])
		stage["barrels"].append(_cell(v))
	var ids := {}
	for gm: Variant in doc.get("gems", []):
		if typeof(gm) != TYPE_DICTIONARY or not _is_cell(gm.get("cell")):
			return _fail(S.ERR_GEM_SHAPE % [gm])
		var id := int(gm.get("id", 0))
		var c := _cell(gm["cell"])
		if id < 1 or id > Grid.GEM_MAX or ids.has(id):
			return _fail(S.ERR_GEM_ID % [Grid.GEM_MAX, id])
		ids[id] = true
		if not _inside(c, w, h):
			return _fail(S.ERR_GEM_OUTSIDE % c)
		if gm.get("buried", false):
			if not Grid.breakable(mat.call(c)):
				return _fail(S.ERR_GEM_BURIED % c)
			cells[(c.y * w + c.x) * 2 + 1] = Grid.pack(0, id)
		else:
			if mat.call(c) != Grid.EMPTY:
				return _fail(S.ERR_GEM_FREE % c)
			stage["free_gems"].append({"id": id, "cell": c})
	stage["gems_total"] = ids.size()
	for v: Variant in doc.get("checkpoints", []):
		var c := _cell(v) if _is_cell(v) else Vector2i(-1, -1)
		if not _inside(c, w, h) or c.y < 1 or mat.call(c) != Grid.EMPTY or mat.call(c - Vector2i(0, 1)) != Grid.EMPTY:
			return _fail(S.ERR_CHECKPOINT % [v])
		stage["checkpoints"].append(c)
	var s: Vector2i = stage["player_start"]
	if mat.call(s) != 0 or s.y < 1 or mat.call(s - Vector2i(0, 1)) != 0:
		return _fail(S.ERR_START)
	var z := exit_zone(stage["exit"])
	for y in range(z.position.y, z.end.y):
		for x in range(z.position.x, z.end.x):
			if not _inside(Vector2i(x, y), w, h) or cells[(y * w + x) * 2] != 0:
				return _fail(S.ERR_EXIT_ZONE % [x, y])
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
