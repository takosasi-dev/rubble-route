# 結果の画面(仕様書 §2・FR-17)。評価・宝石・時間・一番の記録(更新したか)・開いた区域。次の面へ・もう一度・区域選択へ。
# 出てから delay_ms(RESULT_INPUT_DELAY_MS)は決定を受けない(パッドの A は跳ぶと同じなので、連打で押さない)。
extends Control

signal picked(what: String)  # "next" / "again" / "area"

const S := preload("res://core/strings.gd")
const M := preload("res://ui/menu.gd")

var buttons: Array[Button] = []
var _accept_at := 0  # この時刻(ms)より前の決定は受けない(跳ぶの連打で押さない)


## info は world.clear_info、rec は save_store.record_clear の答え、best は保存後の一番の記録。end_note は区域の終わりの一言(区域の途中は空)。
func build(stage_id: String, info: Dictionary, par: float, rec: Dictionary, best: Dictionary, has_next: bool, opened_area: int,
		delay_ms: int = 0, end_note: String = "") -> void:
	_accept_at = Time.get_ticks_msec() + delay_ms
	size = Vector2(M.W, M.H)
	M.backdrop(self)
	add_child(M.place(M.label("%s  %s" % [stage_id, S.RESULT], 36, M.C_DIM), 0, 40, M.W, 56))
	add_child(M.place(M.label(S.RESULT_GRADE % info["grade"], 96, M.C_ACCENT), 0, 110, M.W, 130))
	add_child(M.place(M.label(S.RESULT_LINE % [info["gems"], info["gems_total"], info["seconds"], int(par)], 30), 0, 250, M.W, 50))
	add_child(M.place(M.label(S.RESULT_BEST % [best["grade"], best["seconds"]], 24, M.C_DIM), 0, 305, M.W, 40))
	var note := ""
	if rec["new_best"]:
		note = S.RESULT_NEW_BEST
	if opened_area > 0:
		note += ("   " if note != "" else "") + S.RESULT_AREA_OPEN % opened_area
	if end_note != "":
		note += ("\n" if note != "" else "") + end_note
	add_child(M.place(M.label(note, 24, M.C_TEXT), 0, 345, M.W, 70))
	var items: Array = ([S.B_NEXT] if has_next else []) + [S.B_AGAIN, S.B_AREA]
	var whats: Array = (["next"] if has_next else []) + ["again", "area"]
	buttons = M.column(self, items, 440, 440, 400, 56, 14, 26)
	for i in buttons.size():
		var what: String = whats[i]
		buttons[i].pressed.connect(func() -> void:
			if Time.get_ticks_msec() >= _accept_at:
				picked.emit(what))
	add_child(M.place(M.label(S.HINT_MENU, 16, M.C_DIM), 0, 692, M.W, 24))


func focus_first() -> void:
	buttons[0].grab_focus()


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_cancel") and Time.get_ticks_msec() >= _accept_at:
		get_viewport().set_input_as_handled()
		picked.emit("area")
