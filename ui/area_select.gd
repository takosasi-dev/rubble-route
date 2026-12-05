# 区域選択の画面(仕様書 §2・FR-18)。区域ごとに面のボタンを並べ、一番の記録(評価・時間)と集めた宝石を出す。
# 面は前の面を出ると開く(区域の最初の面は、区域が開いていれば開いている)。区域はボスの面を出ると次が開く(save_store)。戻るでタイトルへ。
extends Control

signal picked(info: Dictionary)
signal back

const S := preload("res://core/strings.gd")
const M := preload("res://ui/menu.gd")
const StageStore := preload("res://core/stage_store.gd")

var buttons: Array[Button] = []
var back_button: Button
var _focus := 0


## areas は StageStore.areas()、gems_total は面の id → 宝石の数、focus_id は最初に選んでおく面、error は面を読めなかった理由(§10)。
func build(store: RefCounted, areas: Array, gems_total: Dictionary, focus_id: String = "", error: String = "") -> void:
	size = Vector2(M.W, M.H)
	M.backdrop(self)
	add_child(M.place(M.label(S.AREA_SELECT, 40, M.C_ACCENT), 0, 24, M.W, 60))
	var y := 100.0
	for a: Dictionary in areas:
		var area: int = a["id"]
		add_child(M.place(M.label((S.AREA_NAME % area) + "  " + str(S.AREA_NAMES.get(area, "")), 28, M.C_TEXT, HORIZONTAL_ALIGNMENT_LEFT), 240, y, 800, 44))
		y += 52
		var prev_clear: bool = store.area_open(area)
		for s: Dictionary in a["stages"]:
			var id: String = s["id"]
			var name := ("%s %s" % [id, S.STAGE_BOSS]) if s["boss"] else id
			var rec: Dictionary = store.record(id)
			var text := S.STAGE_LOCKED % name
			if prev_clear and rec["grade"] != "":
				text = S.STAGE_LINE % [name, rec["grade"], rec["gems"].size(), int(gems_total.get(id, 0)), rec["seconds"]]
			elif prev_clear:
				text = S.STAGE_NEW % name
			var b := M.button(text, 24)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.disabled = not prev_clear
			var info := s
			b.pressed.connect(func() -> void: picked.emit(info))
			add_child(M.place(b, 240, y, 800, 54))
			if id == focus_id or (focus_id == "" and prev_clear):
				_focus = buttons.size()
			buttons.append(b)
			y += 62
			prev_clear = prev_clear and rec["grade"] != ""
	if error != "":
		add_child(M.place(M.label(error, 18, M.C_BAD), 0, 604, M.W, 30))
	back_button = M.button(S.B_BACK, 24)
	back_button.pressed.connect(func() -> void: back.emit())
	add_child(M.place(back_button, 540, 640, 200, 50))
	add_child(M.place(M.label(S.HINT_MENU, 16, M.C_DIM), 0, 692, M.W, 24))


func focus_first() -> void:
	buttons[_focus].grab_focus()


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back.emit()
