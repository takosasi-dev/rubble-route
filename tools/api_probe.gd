# このプロジェクトで使う Godot の API 名が、この版の ClassDB に実在するかを確かめて印字する(仕様書 §0「推測で書かない」)。
# 実行: python tools/gd.py run res://tools/api_probe.gd   全部あれば API_OK、無ければ MISSING の行と終了コード 1。
# 写し元: knock-chain の tools/api_probe.gd(コミット 242bcba)。調べる名前はこのゲームの物。
extends SceneTree

const METHODS := {
	"SpriteFrames": ["add_animation", "remove_animation", "has_animation", "set_animation_speed", "set_animation_loop",
		"get_animation_loop", "add_frame", "get_frame_count"],
	"AnimatedSprite2D": ["play"],
	"FileAccess": ["get_file_as_string"],
	"JSON": ["parse_string"],
	"RegEx": ["create_from_string", "search_all"],
	"SceneTree": ["create_timer", "quit"],
	"OS": ["get_cmdline_user_args", "get_cmdline_args"],
	"CanvasItem": ["draw_line"],
	# マス目の描画(仕様書 §0: TileMapLayer まわりは確かめてから書く)
	"TileMapLayer": ["set_cell", "erase_cell", "get_cell_source_id", "get_cell_atlas_coords", "get_used_cells",
		"update_internals", "map_to_local", "local_to_map"],
	"TileSet": ["add_source", "get_source_count"],
	"TileSetAtlasSource": ["create_tile", "has_tile"],
	"Image": ["create", "fill_rect", "fill"],
	"ImageTexture": ["create_from_image"],
	"Time": ["get_ticks_usec"],
	"Node": ["add_child", "remove_child"],
	"Timer": ["start"],
}
const PROPS := {
	"AnimatedSprite2D": ["sprite_frames", "centered", "offset", "flip_h", "frame", "animation"],
	"AtlasTexture": ["atlas", "region"],
	"Label": ["text", "horizontal_alignment"],
	"TileMapLayer": ["tile_set", "enabled"],
	"TileSet": ["tile_size"],
	"Timer": ["wait_time", "autostart"],
	"TileSetAtlasSource": ["texture", "texture_region_size"],
}
const SIGNALS := {
	"AnimatedSprite2D": ["frame_changed"],
	"Timer": ["timeout"],
}


func _initialize() -> void:
	var missing := 0
	for cls: String in METHODS:
		for m: String in METHODS[cls]:
			if not ClassDB.class_has_method(cls, m):
				print("MISSING method %s.%s" % [cls, m])
				missing += 1
	for cls: String in PROPS:
		var names := ClassDB.class_get_property_list(cls).map(func(p: Dictionary) -> String: return p["name"])
		for p: String in PROPS[cls]:
			if not p in names:
				print("MISSING property %s.%s" % [cls, p])
				missing += 1
	for cls: String in SIGNALS:
		for s: String in SIGNALS[cls]:
			if not ClassDB.class_has_signal(cls, s):
				print("MISSING signal %s.%s" % [cls, s])
				missing += 1
	print("Godot %s" % Engine.get_version_info()["string"])
	if missing == 0:
		print("API_OK")
	quit(1 if missing else 0)
