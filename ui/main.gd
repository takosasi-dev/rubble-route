# Phase 0 の画面: 題名と、Blender で描いた自分の 待機・走る・叩く(左向きも 1 体)、その下に TileMapLayer の床を出し、1 マスずつ書き換える。
# --smoke: 1 秒後に、全員のコマが進んだか・床のマスが書き換わって読み返しが合ったかを見て終わる(合えば SMOKE_OK と終了コード 0)。
# 写し元: knock-chain の ui/main.gd(コミット 242bcba)。床の TileMapLayer を足した。
extends Node2D

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const Sprites := preload("res://ui/sprites.gd")
const Actor := preload("res://ui/actor.gd")
const StageView := preload("res://ui/stage_view.gd")
const FLOOR_Y := 480.0
const FLOOR_W := 28  # 床のマスの数(横)。上の段は材料 1〜4、下の段は金属と岩盤

var actors: Array = []
var marks_seen := 0
var floor_view: StageView
var tiles_changed := 0
var tiles_mismatch := 0


func _ready() -> void:
	_label(S.TITLE, Vector2(0, 90), 64)
	_label(S.SUBTITLE, Vector2(0, 170), 28)
	_label(S.TILE_NOTE, Vector2(0, 610), 20)
	_label(S.PHASE0_NOTE, Vector2(0, 660), 20)
	floor_view = StageView.new()
	floor_view.position = Vector2(640 - FLOOR_W * B.TILE_PX / 2.0, FLOOR_Y)
	add_child(floor_view)
	for x in FLOOR_W:
		floor_view.show_cell(Vector2i(x, 0), _floor_mat(x))
		floor_view.show_cell(Vector2i(x, 1), 5 + x % 2)
	var demo := Timer.new()
	demo.wait_time = B.DEMO_TILE_SECONDS
	demo.autostart = true
	demo.timeout.connect(_demo_tile)
	add_child(demo)
	var sheet := Sprites.load_sheet("player")
	if sheet.is_empty():
		_label(S.SHEET_MISSING, Vector2(0, 360), 28)
	else:
		var row := [["idle", 1], ["run", 1], ["smash", 1], ["smash", -1]]
		for i in row.size():
			var x := 1280.0 * (i + 1) / (row.size() + 1)
			var a: AnimatedSprite2D = Actor.new()
			a.position = Vector2(x, FLOOR_Y)
			add_child(a)
			a.setup(sheet, row[i][0], row[i][1])
			a.mark.connect(func(_m: String) -> void: marks_seen += 1)
			actors.append(a)
			var text: String = S.ANIM_LABELS[row[i][0]] + (S.LEFT_SUFFIX if row[i][1] < 0 else "")
			_label(text, Vector2(x - 640, FLOOR_Y + 2 * B.TILE_PX + 6), 22)
	if "--smoke" in OS.get_cmdline_user_args() or "--smoke" in OS.get_cmdline_args():
		get_tree().create_timer(B.SMOKE_SECONDS).timeout.connect(_smoke_end)


func _floor_mat(x: int) -> int:
	return 1 + x % 4


## 上の段を左から 1 マスずつ: ひび → 消す → 戻す。書いた直後に材料と傷の段を読み返して数える。
func _demo_tile() -> void:
	var col := (tiles_changed / 3) % FLOOR_W
	var step := tiles_changed % 3
	var cell := Vector2i(col, 0)
	var want := 0 if step == 1 else _floor_mat(col)
	var damage := 1 if step == 0 else 0
	floor_view.show_cell(cell, want, damage)
	if floor_view.shown_mat(cell) != want or (want != 0 and floor_view.get_cell_atlas_coords(cell).y != damage):
		tiles_mismatch += 1
	tiles_changed += 1


func _label(text: String, pos: Vector2, size: int) -> void:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = Vector2(1280, size * 1.5)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	add_child(l)


func _smoke_end() -> void:
	var moved := actors.filter(func(a: AnimatedSprite2D) -> bool: return a.frames_seen > 0).size()
	var ok := not actors.is_empty() and moved == actors.size() and tiles_changed >= 3 and tiles_mismatch == 0  # 3 回 = ひび・消す・戻す
	print("SMOKE actors=%d moved=%d marks=%d tiles_changed=%d tiles_mismatch=%d" % [actors.size(), moved, marks_seen, tiles_changed, tiles_mismatch])
	if ok:
		print("SMOKE_OK")
	get_tree().quit(0 if ok else 1)
