# 絵の通り道のテスト: シートの表が共通 §5.3 の形で読め、動きとコマの数・印・足元の点が合う。色の表が palette.py と同じ。
# 写し元: knock-chain の tests/test_art.gd(コミット 242bcba)。動きの名前をこのゲームにし、破片のシートを足した。
extends "res://tests/suite.gd"

const Sprites := preload("res://ui/sprites.gd")
const Actor := preload("res://ui/actor.gd")
const Kit := preload("res://ui/kit.gd")


func test_player_sheet_loads() -> bool:
	var s := Sprites.load_sheet("player")
	ok(not s.is_empty(), "player のシートを読めない")
	if s.is_empty():
		return true
	var f: SpriteFrames = s["frames"]
	for anim: String in ["idle", "run", "smash"]:
		ok(f.has_animation(anim), "動き %s が無い" % anim)
		ok(f.get_frame_count(anim) >= 2, "動き %s のコマが少ない" % anim)
	eq(f.get_animation_loop("smash"), false, "叩くは繰り返さない")
	eq(f.get_animation_loop("run"), true, "走るは繰り返す")
	eq(float(s["scale"]), 0.5, "2 倍で描いて半分で出す(共通 §5.2)")
	return true


func test_sheet_counts_match_json() -> bool:
	for thing: String in ["player", "debris"]:
		var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sprites/%s.json" % thing))
		var s := Sprites.load_sheet(thing)
		for anim: String in doc["animations"]:
			eq(s["frames"].get_frame_count(anim), doc["animations"][anim]["frames"].size(), "%s/%s のコマの数" % [thing, anim])
	return true


func test_debris_sheet_has_dirt_and_brick() -> bool:
	# 破片は 1 コマ = 1 かけら(art_src/debris.py)。§8.1 は土とれんがの破片
	var s := Sprites.load_sheet("debris")
	ok(not s.is_empty(), "debris のシートを読めない")
	if s.is_empty():
		return true
	for kind: String in ["dirt", "brick"]:
		ok(s["frames"].has_animation(kind), "破片 %s が無い" % kind)
		ok(s["frames"].get_frame_count(kind) >= 4, "破片 %s のかけらが少ない" % kind)
	return true


func test_smash_has_hit_mark() -> bool:
	var s := Sprites.load_sheet("player")
	var found := 0
	for m: Array in s["marks"]["smash"]:
		if "hit" in m:
			found += 1
	eq(found, 1, "叩くの印 hit はちょうど 1 コマ")
	return true


func test_actor_stands_on_pivot() -> bool:
	var s := Sprites.load_sheet("player")
	var right: AnimatedSprite2D = Actor.new()
	var left: AnimatedSprite2D = Actor.new()
	right.setup(s, "idle", 1)
	left.setup(s, "idle", -1)
	var p: Vector2 = s["pivots"]["idle"][0]
	var w: float = s["size"]["idle"][0].x
	eq(right.offset, -p, "右向きの足元")
	eq(left.offset, Vector2(-(w - p.x), -p.y), "左向きは足元の点も左右を返す")
	right.free()
	left.free()
	return true


func test_palette_matches_art_src() -> bool:
	var text := FileAccess.get_file_as_string("res://art_src/palette.py")
	ok(not text.is_empty(), "art_src/palette.py を読めない")
	var re := RegEx.create_from_string("\"(\\w+)\":\\s*\"(#[0-9A-Fa-f]{6})\"")
	var py := {}
	for m in re.search_all(text):
		py[m.get_string(1)] = m.get_string(2).to_upper()
	eq(py, Kit.PALETTE, "palette.py と ui/kit.gd の色")
	return true
