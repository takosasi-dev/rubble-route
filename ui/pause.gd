# 一時停止の画面(仕様書 §2・FR-19)。遊んでいる面の上に暗い地を敷いて出す。続ける・面の最初から・設定・区域選択へ。
# 戻る(B・Esc)と一時停止(Start・Esc)は続ける。窓のフォーカスが外れた時・パッドが抜けた時は main が出す。
extends Control

signal picked(what: String)  # "resume" / "retry" / "settings" / "area"

const S := preload("res://core/strings.gd")
const M := preload("res://ui/menu.gd")

var buttons: Array[Button] = []


func build() -> void:
	size = Vector2(M.W, M.H)
	M.backdrop(self, Color(M.C_BG, 0.82))
	add_child(M.place(M.label(S.PAUSE, 44, M.C_ACCENT), 0, 120, M.W, 70))
	buttons = M.column(self, [S.B_RESUME, S.B_RETRY, S.B_SETTINGS, S.B_AREA], 440, 230, 400, 60, 16, 28)
	for pair: Array in [[0, "resume"], [1, "retry"], [2, "settings"], [3, "area"]]:
		var what: String = pair[1]
		buttons[pair[0]].pressed.connect(func() -> void: picked.emit(what))
	add_child(M.place(M.label(S.HINT_MENU, 16, M.C_DIM), 0, 692, M.W, 24))


func focus_first() -> void:
	buttons[0].grab_focus()


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_cancel") or ev.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		picked.emit("resume")
