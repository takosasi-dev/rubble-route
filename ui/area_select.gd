# 区域選択の画面(仕様書 §2・FR-18)。1 頁に 1 区域(区域の名前と、面とボスのボタン)。左右で区域を替える(閉じた区域も見られるが押せない)。
# 面は前の面を出ると開く(区域の最初の面は、区域が開いていれば開いている)。区域はボスの面を出ると次が開く(save_store)。面のボタンには一番の記録と宝石。戻るでタイトルへ。
extends Control

signal picked(info: Dictionary)
signal back

const S := preload("res://core/strings.gd")
const M := preload("res://ui/menu.gd")

var buttons: Array[Button] = []  # 今の頁の面のボタン
var back_button: Button
var page := 0  # 見ている区域(areas の添字)
var _store: RefCounted
var _areas: Array = []
var _gems_total := {}
var _error := ""
var _focus := -1
var _held := 0  # 頁を替えた左右の向き(離すまで同じ向きでは替えない)


## areas は StageStore.areas()、gems_total は面の id → 宝石の数、focus_id は最初に選んでおく面(その区域の頁を開く。空なら開いている一番後ろの区域)、
## error は面を読めなかった理由(§10)。
func build(store: RefCounted, areas: Array, gems_total: Dictionary, focus_id: String = "", error: String = "") -> void:
	_store = store
	_areas = areas
	_gems_total = gems_total
	_error = error
	page = 0
	var found := false
	for i in areas.size():
		for s: Dictionary in areas[i]["stages"]:
			if s["id"] == focus_id:
				page = i
				found = true
		if not found and store.area_open(areas[i]["id"]):
			page = i
	_render(focus_id)


func _render(focus_id: String) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	buttons.clear()
	_focus = -1
	size = Vector2(M.W, M.H)
	M.backdrop(self)
	add_child(M.place(M.label(S.AREA_SELECT, 40, M.C_ACCENT), 0, 20, M.W, 56))
	if not _areas.is_empty():
		var a: Dictionary = _areas[page]
		var area: int = a["id"]
		var open: bool = _store.area_open(area)
		add_child(M.place(M.label((S.AREA_NAME % area) + "  " + str(S.AREA_NAMES.get(area, "")), 30, M.C_TEXT), 0, 80, M.W, 44))
		add_child(M.place(M.label(S.AREA_PAGE % [page + 1, _areas.size()] + ("" if open else "   " + S.AREA_LOCKED), 18, M.C_DIM), 0, 124, M.W, 28))
		var y := 162.0
		var prev_clear := open
		for s: Dictionary in a["stages"]:
			var id: String = s["id"]
			var name := ("%s %s  %s" % [id, S.STAGE_BOSS, S.BOSS_NAMES.get(area, "")]) if s["boss"] else id
			var rec: Dictionary = _store.record(id)
			var text := S.STAGE_LOCKED % name
			if prev_clear and rec["grade"] != "":
				text = S.STAGE_LINE % [name, rec["grade"], rec["gems"].size(), int(_gems_total.get(id, 0)), rec["seconds"]]
			elif prev_clear:
				text = S.STAGE_NEW % name
			var b := M.button(text, 24)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.disabled = not prev_clear
			var info := s
			b.pressed.connect(func() -> void: picked.emit(info))
			add_child(M.place(b, 240, y, 800, 54))
			if id == focus_id or (focus_id == "" and prev_clear):
				_focus = buttons.size()  # 選んだ面か、開いている一番後ろの面
			buttons.append(b)
			y += 62
			prev_clear = prev_clear and rec["grade"] != ""
	if _error != "":
		add_child(M.place(M.label(_error, 18, M.C_BAD), 0, 604, M.W, 30))
	back_button = M.button(S.B_BACK, 24)
	back_button.pressed.connect(func() -> void: back.emit())
	add_child(M.place(back_button, 540, 640, 200, 50))
	add_child(M.place(M.label(S.HINT_MENU, 16, M.C_DIM), 0, 692, M.W, 24))


func focus_first() -> void:
	if _focus >= 0 and not buttons[_focus].disabled:
		buttons[_focus].grab_focus()
	else:
		back_button.grab_focus()


## フォーカスのある面の id(面のボタンに無ければ空)。
func focused_id() -> String:
	for i in buttons.size():
		if buttons[i].has_focus():
			return _areas[page]["stages"][i]["id"]
	return ""


## 左右で区域の頁を替える(面のボタンは縦にしか並ばないので、左右はフォーカスの移動より先にここで受ける)。
func turn_page(d: int) -> void:
	if _areas.is_empty():
		return
	page = posmod(page + d, _areas.size())
	_render("")
	focus_first()


func _input(ev: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	# スティックは倒している間ずっと「押した」が続けて来るので、同じ向きは戻すまで 1 回だけ替える
	if _held != 0 and ev.is_action_released("ui_left" if _held < 0 else "ui_right"):
		_held = 0
	for pair: Array in [["ui_left", -1], ["ui_right", 1]]:
		if ev.is_action_pressed(pair[0]):
			get_viewport().set_input_as_handled()
			if _held != pair[1]:
				_held = pair[1]
				turn_page(pair[1])
			return


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back.emit()
