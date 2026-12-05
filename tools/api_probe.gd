# このプロジェクトで使う Godot の API 名が、この版の ClassDB に実在するかを確かめて印字する(仕様書 §0「推測で書かない」)。
# 実行: python tools/gd.py run res://tools/api_probe.gd   全部あれば API_OK、無ければ MISSING の行と終了コード 1。
# 写し元: knock-chain の tools/api_probe.gd(コミット 242bcba)。調べる名前はこのゲームの物。
extends SceneTree

const METHODS := {
	"SpriteFrames": ["add_animation", "remove_animation", "has_animation", "set_animation_speed", "set_animation_loop",
		"get_animation_loop", "add_frame", "get_frame_count"],
	"AnimatedSprite2D": ["play"],
	"JSON": ["parse_string"],
	"RegEx": ["create_from_string", "search_all"],
	"SceneTree": ["create_timer", "quit"],
	"OS": ["get_cmdline_user_args", "get_cmdline_args"],
	# マス目の描画(仕様書 §0: TileMapLayer まわりは確かめてから書く)は下の TileMapLayer
	"TileSet": ["add_source", "get_source_count"],
	"TileSetAtlasSource": ["create_tile", "has_tile"],
	"ImageTexture": ["create_from_image"],
	"Node": ["add_child", "remove_child"],
	"Timer": ["start"],
	# Phase 1(core の面の読み込み・ui の画面・破片・音・入力)
	"FileAccess": ["get_file_as_string", "get_file_as_bytes", "file_exists", "open", "store_string", "close"],
	"Image": ["create", "fill_rect", "fill", "load_png_from_buffer", "get_pixel", "set_pixel", "get_width", "get_height", "get_region",
		"is_compressed", "decompress", "clear_mipmaps"],
	"Texture2D": ["get_image"],
	"ResourceLoader": ["exists"],
	"ProjectSettings": ["globalize_path"],
	"Time": ["get_ticks_usec", "get_ticks_msec"],
	"Engine": ["get_process_frames", "get_main_loop"],
	"InputMap": ["add_action", "action_add_event", "has_action"],
	"Input": ["is_action_pressed"],
	"Camera2D": ["make_current"],
	"TileMapLayer": ["set_cell", "erase_cell", "get_cell_source_id", "get_cell_atlas_coords", "get_used_cells",
		"update_internals", "map_to_local", "local_to_map", "clear"],
	"AudioStreamPlayer": ["play"],
	"Control": ["add_theme_font_size_override", "add_theme_color_override", "add_theme_constant_override"],
	# Phase 2(チェックポイントの写し・面の一覧・物の形)
	"Object": ["get_property_list", "get_script", "set", "get"],
	"DirAccess": ["get_directories_at", "get_files_at"],
	"CanvasItem": ["draw_line", "draw_rect", "draw_circle", "draw_arc", "queue_redraw", "get_viewport_rect", "draw_colored_polygon", "draw_polyline"],
}
const PROPS := {
	"AnimatedSprite2D": ["sprite_frames", "centered", "offset", "flip_h", "frame", "animation"],
	"AtlasTexture": ["atlas", "region"],
	"TileMapLayer": ["tile_set", "enabled"],
	"TileSet": ["tile_size"],
	"Timer": ["wait_time", "autostart"],
	"TileSetAtlasSource": ["texture", "texture_region_size"],
	"Camera2D": ["offset", "position"],
	"CPUParticles2D": ["amount", "lifetime", "one_shot", "explosiveness", "emitting", "texture", "direction", "spread",
		"initial_velocity_min", "initial_velocity_max", "gravity", "angular_velocity_min", "angular_velocity_max",
		"scale_amount_min", "scale_amount_max", "anim_offset_min", "anim_offset_max", "color", "material"],
	"CanvasItemMaterial": ["particles_animation", "particles_anim_h_frames", "particles_anim_v_frames", "particles_anim_loop"],
	"InputEventKey": ["physical_keycode"],
	"InputEventJoypadButton": ["button_index"],
	"InputEventJoypadMotion": ["axis", "axis_value"],
	"AudioStreamPlayer": ["stream", "volume_db"],
	"CanvasItem": ["modulate"],
	"Label": ["text", "horizontal_alignment", "size", "position"],
}
const SIGNALS := {
	"AnimatedSprite2D": ["frame_changed"],
	"Timer": ["timeout"],
	"CPUParticles2D": ["finished"],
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
