# マス目の絵(TileMapLayer)。色だけの仮のマス(材料 6 種 × 傷の段 2)をコードで組む。マスの絵は Phase 5(FR-23)。
# マスの正は core/grid.gd(INV-2)。最初に grid_dump() を写し、その後は tile_changed の events を写すだけで、マスの中身を決めない。埋まった宝石のマスも写す(gems)。
extends TileMapLayer

const Kit := preload("res://ui/kit.gd")
const B := preload("res://core/balance.gd")
const MATS := ["dirt", "brick", "stone", "glass", "metal", "bedrock"]  # 材料 1〜6(仕様書 §9.4)の色の名前
const DAMAGE_ROWS := 2  # 傷の段(0 = 無傷、1 = ひび)。アトラスの行

var gems := {}  # 埋まった宝石のマス → 宝石の id(field_view がかすかに光らせる D-11)


func _init() -> void:
	tile_set = make_tile_set()


## 仮のアトラス: 列 = 材料 - 1、行 = 傷の段。縁を暗くしてマスの境目を見せる。
static func make_tile_set() -> TileSet:
	var t: int = B.TILE_PX
	var img := Image.create(t * MATS.size(), t * DAMAGE_ROWS, false, Image.FORMAT_RGBA8)
	var src := TileSetAtlasSource.new()
	for i in MATS.size():
		for d in DAMAGE_ROWS:
			var c := Kit.color(MATS[i]).darkened(0.3 * d)
			img.fill_rect(Rect2i(i * t, d * t, t, t), c.darkened(0.35))
			img.fill_rect(Rect2i(i * t + 2, d * t + 2, t - 4, t - 4), c)
	src.texture = ImageTexture.create_from_image(img)
	src.texture_region_size = Vector2i(t, t)
	for i in MATS.size():
		for d in DAMAGE_ROWS:
			src.create_tile(Vector2i(i, d))
	var ts := TileSet.new()
	ts.tile_size = Vector2i(t, t)
	ts.add_source(src, 0)
	return ts


## 材料 mat(1〜6)と傷の段 damage を cell に写す。mat 0 は空(消す)。
func show_cell(cell: Vector2i, mat: int, damage: int = 0, gem: int = 0) -> void:
	if gem > 0 and mat != 0:
		gems[cell] = gem
	else:
		gems.erase(cell)
	if mat == 0:
		erase_cell(cell)
	else:
		set_cell(cell, 0, Vector2i(mat - 1, mini(damage, DAMAGE_ROWS - 1)))


## core の grid_dump() で全部を写す(最初に 1 回)。
func load_dump(dump: Dictionary) -> void:
	clear()
	gems.clear()
	var cells: PackedByteArray = dump["cells"]
	var w: int = dump["w"]
	for i in range(0, cells.size(), 2):
		if cells[i] != 0:
			show_cell(Vector2i((i / 2) % w, (i / 2) / w), cells[i], cells[i + 1] & 3, cells[i + 1] >> 2)  # 2 バイト目 = 傷(下 2 ビット)と宝石


## core の events のうち tile_changed だけを写す(INV-2: ここからマスを決めない)。
func apply(e: Dictionary) -> void:
	if e["type"] == "tile_changed":
		show_cell(Vector2i(e["x"], e["y"]), e["mat"], e["damage"], int(e.get("gem", 0)))


## 写っている材料(空は 0)。
func shown_mat(cell: Vector2i) -> int:
	return 0 if get_cell_source_id(cell) < 0 else get_cell_atlas_coords(cell).x + 1
