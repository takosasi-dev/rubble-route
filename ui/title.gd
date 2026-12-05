# タイトルの画面(仕様書 §2・§3)。はじめる(区域選択へ)・設定・終わる。保存を読めなかった時は、その知らせを出す。
extends Control

signal chosen(what: String)  # "start" / "settings" / "quit"

const S := preload("res://core/strings.gd")
const M := preload("res://ui/menu.gd")

var buttons: Array[Button] = []


func build(load_failed: bool, version: String) -> void:
	size = Vector2(M.W, M.H)
	M.backdrop(self)
	add_child(M.place(M.label(S.TITLE, 84, M.C_ACCENT), 0, 110, M.W, 120))
	add_child(M.place(M.label(S.TAGLINE, 28, M.C_DIM), 0, 230, M.W, 50))
	if load_failed:
		add_child(M.place(M.label(S.LOAD_FAILED, 20, M.C_BAD), 0, 290, M.W, 36))
	buttons = M.column(self, [S.B_START, S.B_SETTINGS, S.B_QUIT], 440, 350, 400, 64, 18, 30)
	for pair: Array in [[0, "start"], [1, "settings"], [2, "quit"]]:
		var what: String = pair[1]
		buttons[pair[0]].pressed.connect(func() -> void: chosen.emit(what))
	add_child(M.place(M.label(S.VERSION % version, 18, M.C_DIM, HORIZONTAL_ALIGNMENT_LEFT), 24, 676, 200, 30))
	add_child(M.place(M.label(S.HINT_MENU, 18, M.C_DIM), 0, 676, M.W, 30))


func focus_first() -> void:
	buttons[0].grab_focus()
