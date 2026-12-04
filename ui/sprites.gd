# assets/sprites/<物>.json(共通 §5.3 の形)とシートから SpriteFrames を組む(インポーターは作らない)。
# 写し元: knock-chain の ui/sprites.gd(コミット 242bcba)。
# 足元の点(pivot)と印(marks)はコマごとに持ち、Actor が offset と演出に使う。当たりの時刻には使わない(共通 §5.2)。
extends RefCounted

const DIR := "res://assets/sprites"


## 読めなければ空の辞書。{frames: SpriteFrames, scale: float, pivots: {動き: [Vector2]}, marks: {動き: [[印]]}, size: {動き: [Vector2]}}
static func load_sheet(thing: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(DIR.path_join(thing + ".json"))
	var doc: Variant = JSON.parse_string(text)
	if typeof(doc) != TYPE_DICTIONARY or int(doc.get("version", 0)) != 1:
		push_error("シートの表を読めない: %s" % thing)
		return {}
	var tex := load(DIR.path_join(thing + ".png")) as Texture2D
	if tex == null:
		push_error("シートの画像を読めない: %s" % thing)
		return {}
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	var pivots := {}
	var marks := {}
	var sizes := {}
	for anim: String in doc["animations"]:
		var a: Dictionary = doc["animations"][anim]
		frames.add_animation(anim)
		frames.set_animation_speed(anim, float(a["fps"]))
		frames.set_animation_loop(anim, bool(a["loop"]))
		pivots[anim] = []
		marks[anim] = []
		sizes[anim] = []
		for fr: Dictionary in a["frames"]:
			var at := AtlasTexture.new()
			at.atlas = tex
			at.region = Rect2(fr["x"], fr["y"], fr["w"], fr["h"])
			frames.add_frame(anim, at)
			pivots[anim].append(Vector2(fr["pivot"][0], fr["pivot"][1]))
			marks[anim].append(Array(fr["marks"]))
			sizes[anim].append(Vector2(fr["w"], fr["h"]))
	return {"frames": frames, "scale": float(doc["scale"]), "pivots": pivots, "marks": marks, "size": sizes}
