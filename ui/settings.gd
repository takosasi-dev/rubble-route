# 設定の画面(仕様書 §2・FR-20・FR-21)。音量(5 段)・画面の揺れ(なし・半分・普通)・白く光る(入・切)・キーの割り当て。
# 変えたらすぐ保存し(save_store)、changed で main がその場で効かせる。選んでいる値は字の色で見せる。
# キーの割り当て: 動作のボタンを押すと、次に押したキーをその動作に割り当てる(他の動作と同じキーなら入れ替える。Esc でやめる)。
extends Control

signal changed
signal back

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const M := preload("res://ui/menu.gd")

var store: RefCounted
var keys_page := false
var waiting := ""  # キーを待っている動作
var _rows: Dictionary = {}  # 項目 → ボタンの列
var _first: Button
var _key_label: Callable  # 動作 → 今のキーの名前(main が渡す)
var _set_key: Callable  # (動作, キー) → 割り当てて保存する(main が渡す)
var _reset_keys: Callable


func build(p_store: RefCounted, key_label: Callable, set_key: Callable, reset_keys: Callable) -> void:
	store = p_store
	_key_label = key_label
	_set_key = set_key
	_reset_keys = reset_keys
	size = Vector2(M.W, M.H)
	_show_main()


func _clear() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_rows.clear()


func _show_main() -> void:
	keys_page = false
	waiting = ""
	_clear()
	M.backdrop(self)
	add_child(M.place(M.label(S.SETTINGS, 40, M.C_ACCENT), 0, 30, M.W, 60))
	var vol: Array = []
	for i in B.VOLUME_STEPS.size():
		vol.append(str(int(B.VOLUME_STEPS[i] * 100)))
	_row("volume", S.SET_VOLUME, vol, 120)
	_row("shake", S.SET_SHAKE, S.SHAKE_NAMES, 230)
	_row("flash", S.SET_FLASH, [S.ON, S.OFF], 340)
	var keys := M.button(S.B_KEYS, 26)
	keys.pressed.connect(func() -> void:
		_show_keys()
		focus_first())
	add_child(M.place(keys, 440, 470, 400, 56))
	var ret := M.button(S.B_BACK, 26)
	ret.pressed.connect(func() -> void: back.emit())
	add_child(M.place(ret, 440, 550, 400, 56))
	add_child(M.place(M.label(S.HINT_MENU, 16, M.C_DIM), 0, 692, M.W, 24))
	_first = _rows["volume"][int(store.settings()["volume"])]
	_paint()


func _row(key: String, caption: String, names: Array, y: float) -> void:
	add_child(M.place(M.label(caption, 26, M.C_TEXT, HORIZONTAL_ALIGNMENT_LEFT), 180, y, 300, 40))
	var bs: Array[Button] = []
	var w := 900.0 / names.size() - 12.0
	for i in names.size():
		var b := M.button(str(names[i]), 24)
		var v: Variant = i if key != "flash" else (i == 0)
		b.pressed.connect(func() -> void:
			store.set_setting(key, v)
			_paint()
			changed.emit())
		add_child(M.place(b, 180 + i * (w + 12.0), y + 44, w, 52))
		bs.append(b)
	_rows[key] = bs


func _paint() -> void:
	var st: Dictionary = store.settings()
	for key: String in _rows:
		var bs: Array = _rows[key]
		for i in bs.size():
			var on: bool = (i == 0) == bool(st["flash"]) if key == "flash" else i == int(st[key])
			(bs[i] as Button).add_theme_color_override("font_color", M.C_ACCENT if on else M.C_DIM)
			(bs[i] as Button).add_theme_color_override("font_focus_color", M.C_ACCENT if on else M.C_TEXT)


func _show_keys(focus_action: String = "") -> void:
	keys_page = true
	waiting = ""
	_clear()
	M.backdrop(self)
	add_child(M.place(M.label(S.KEYS, 34, M.C_ACCENT), 0, 24, M.W, 54))
	var y := 90.0
	_first = null
	for action: String in B.REMAP_ACTIONS:
		var b := M.button(S.KEY_LINE % [S.ACTION_NAMES[action], _key_label.call(action)], 22)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func() -> void: _wait(action, b))
		add_child(M.place(b, 340, y, 600, 50))
		if _first == null or action == focus_action:
			_first = b
		y += 58
	var reset := M.button(S.B_KEYS_RESET, 22)
	reset.pressed.connect(func() -> void:
		_reset_keys.call()
		_show_keys()
		focus_first())
	add_child(M.place(reset, 340, y + 8, 290, 50))
	var ret := M.button(S.B_BACK, 22)
	ret.pressed.connect(func() -> void:
		_show_main()
		focus_first())
	add_child(M.place(ret, 650, y + 8, 290, 50))
	add_child(M.place(M.label(S.HINT_MENU, 16, M.C_DIM), 0, 692, M.W, 24))


func _wait(action: String, b: Button) -> void:
	waiting = action
	b.text = S.KEY_WAIT % S.ACTION_NAMES[action]


func focus_first() -> void:
	if _first != null:
		_first.grab_focus()


func _input(ev: InputEvent) -> void:
	# キーを待っている間は、次に押したキー(Esc 以外)を割り当てる。ボタンの決定より先に取る
	if waiting == "" or not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	get_viewport().set_input_as_handled()
	var action := waiting
	if (ev as InputEventKey).physical_keycode != KEY_ESCAPE:
		_set_key.call(action, (ev as InputEventKey).physical_keycode)
	_show_keys(action)
	focus_first()


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if keys_page:
			_show_main()
			focus_first()
		else:
			back.emit()
