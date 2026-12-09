# 画面一式と保存(Phase 3): 壊れた保存は save.broken.json に退避して新しく始める・一番の記録は「評価が上、同じ評価なら時間」・宝石は合わせて持つ・
# 設定はすぐ保存されて効く・パッドとキーの入力で全部の画面のフォーカスが動き、押せて、戻れる(タイトル・区域選択・面・一時停止・設定・結果)・
# 窓のフォーカスが外れたら一時停止・キーの割り当て(入れ替え)。保存はテスト用のファイルに書く(本物の保存に触らない)。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const World := preload("res://core/world.gd")
const SaveStore := preload("res://save/save_store.gd")
const MainScene := preload("res://ui/main.tscn")
const Title := preload("res://ui/title.gd")
const AreaSelect := preload("res://ui/area_select.gd")
const Result := preload("res://ui/result.gd")
const Settings := preload("res://ui/settings.gd")
const Pause := preload("res://ui/pause.gd")
const StageStore := preload("res://core/stage_store.gd")
const Bot := preload("res://tests/bot.gd")
const PATH := "user://test_save.json"
const BROKEN := "user://test_save.broken.json"


func _clean() -> void:
	for p: String in [PATH, BROKEN]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


func _write(text: String) -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func test_broken_save_is_moved_aside() -> bool:
	for bad: String in ["{ これは json でない", "[1, 2]", "{\"version\": 99}"]:
		_clean()
		_write(bad)
		var s := SaveStore.new(PATH)
		ok(s.load_failed, "読めない保存を見つける: %s" % bad)
		ok(FileAccess.file_exists(BROKEN), "save.broken.json に退避する: %s" % bad)
		eq(FileAccess.get_file_as_string(BROKEN), bad, "退避した中身はそのまま")
		ok(not FileAccess.file_exists(PATH), "壊れた保存は消して新しく始める")
		eq(s.data, SaveStore.defaults(), "既定値で始める")
	_clean()
	var fresh := SaveStore.new(PATH)
	ok(not fresh.load_failed and not FileAccess.file_exists(BROKEN), "保存が無いだけなら退避しない")
	return true


func test_record_best_and_gems_and_area() -> bool:
	_clean()
	var s := SaveStore.new(PATH)
	ok(s.record_clear("1-1", "B", 80.0, [1])["new_best"], "初めては記録")
	ok(s.record_clear("1-1", "A", 120.0, [2])["new_best"], "評価が上なら時間が長くても記録")
	ok(not s.record_clear("1-1", "B", 30.0, [])["new_best"], "評価が下なら記録しない")
	ok(s.record_clear("1-1", "A", 100.0, [])["new_best"], "同じ評価で時間が短いと記録")
	ok(not s.record_clear("1-1", "A", 110.0, [3])["new_best"], "同じ評価で時間が長いと記録しない")
	var again := SaveStore.new(PATH)  # ディスクから読み直す
	eq(again.record("1-1"), {"grade": "A", "seconds": 100.0, "gems": [1, 2, 3]}, "一番の記録と、集めた宝石を合わせた物が残る")
	ok(not again.area_open(2), "区域 2 はまだ")
	s.record_clear("1-B", "B", 50.0, [], 2)
	ok(SaveStore.new(PATH).area_open(2), "ボスの面を出ると次の区域が開く(FR-18)")
	_clean()
	return true


# --- 本物の画面(ui/main.tscn)にパッドとキーの入力を流す ---

func _main() -> Node:
	_clean()
	var m: Node = MainScene.instantiate()
	m.save_path = PATH
	m.result_delay_ms = 0
	(Engine.get_main_loop() as SceneTree).root.add_child(m)
	return m


func _pad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = button
		e.pressed = pressed
		(Engine.get_main_loop() as SceneTree).root.push_input(e)


func _key(key: Key) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = key
		e.physical_keycode = key
		e.pressed = pressed
		(Engine.get_main_loop() as SceneTree).root.push_input(e)


func _focus() -> Control:
	return (Engine.get_main_loop() as SceneTree).root.gui_get_focus_owner()


func _free(m: Node) -> void:
	m.get_parent().remove_child(m)
	m.free()
	_clean()


func test_title_area_and_back_with_pad() -> bool:
	var m := _main()
	ok(m.screen is Title, "タイトルから始まる")
	var t: Title = m.screen
	eq(_focus(), t.buttons[0], "最初は「はじめる」にフォーカス")
	_pad(JOY_BUTTON_DPAD_DOWN)
	eq(_focus(), t.buttons[1], "十字キーの下で「設定」へ")
	_pad(JOY_BUTTON_DPAD_UP)
	_pad(JOY_BUTTON_A)
	ok(m.screen is AreaSelect, "A で区域選択へ")
	var a: AreaSelect = m.screen
	eq(a.buttons.size(), 6, "区域 1 は 5 面とボス")
	ok(not a.buttons[0].disabled and a.buttons[1].disabled, "最初は 1-1 だけ開いている")
	eq(_focus(), a.buttons[0], "1-1 にフォーカス")
	_pad(JOY_BUTTON_B)
	ok(m.screen is Title, "B でタイトルへ戻る")
	_key(KEY_ENTER)
	ok(m.screen is AreaSelect, "Enter でも決められる")
	_key(KEY_ESCAPE)
	ok(m.screen is Title, "Esc でも戻れる")
	var sp := InputEventKey.new()
	sp.keycode = KEY_SPACE
	sp.physical_keycode = KEY_SPACE
	sp.pressed = true
	(Engine.get_main_loop() as SceneTree).root.push_input(sp)
	ok(m.screen is Title, "Space(跳ぶ)では決めない")
	_free(m)
	return true


func test_settings_apply_and_save_with_pad() -> bool:
	var m := _main()
	_pad(JOY_BUTTON_DPAD_DOWN)
	_pad(JOY_BUTTON_A)
	ok(m.screen is Settings, "タイトルの「設定」へ")
	# 最初のフォーカスは今の音量。下へ 2 回で揺れ → 光の段。左端の「入」から右へ 1 つで「切」
	eq(_focus(), m.screen._rows["volume"][B.DEFAULT_VOLUME], "今の音量にフォーカス")
	_pad(JOY_BUTTON_DPAD_DOWN)
	ok(_focus() in m.screen._rows["shake"], "下で揺れの段へ")
	for i in 3:
		_pad(JOY_BUTTON_DPAD_LEFT)
	_pad(JOY_BUTTON_A)
	eq(int(m.store.settings()["shake"]), 0, "揺れ なし を選ぶ")
	eq(m.shake_scale(), 0.0, "揺れ 0 がすぐ効く")
	_pad(JOY_BUTTON_DPAD_DOWN)
	_pad(JOY_BUTTON_DPAD_RIGHT)
	_pad(JOY_BUTTON_A)
	eq(m.flash_on(), false, "白い光を切る")
	var disk := SaveStore.new(PATH)
	eq([int(disk.settings()["shake"]), disk.settings()["flash"]], [0, false], "変えたらすぐ保存される")
	_pad(JOY_BUTTON_B)
	ok(m.screen is Title, "B でタイトルへ")
	_free(m)
	return true


func test_play_pause_focus_out_and_result() -> bool:
	var m := _main()
	m.store.set_setting("shake", 0)
	_pad(JOY_BUTTON_A)
	_pad(JOY_BUTTON_A)
	ok(m.play != null and m.screen == null, "1-1 を遊ぶ")
	eq(m.play.fx.shake_scale, 0.0, "設定の揺れ 0 が面に効く")
	_pad(JOY_BUTTON_START)
	ok(m.overlay is Pause and not m.play.running, "Start で一時停止")
	var t0: int = m.play.world.tick
	m.play._process(0.5)
	eq(m.play.world.tick, t0, "一時停止の間は進まない")
	_pad(JOY_BUTTON_B)
	ok(m.overlay == null and m.play.running, "B で続ける")
	m._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	ok(m.overlay is Pause, "窓のフォーカスが外れたら一時停止(FR-19)")
	_pad(JOY_BUTTON_DPAD_DOWN)
	_pad(JOY_BUTTON_DPAD_DOWN)
	_pad(JOY_BUTTON_A)
	ok(m.overlay is Settings, "一時停止から設定へ")
	_pad(JOY_BUTTON_B)
	ok(m.overlay is Pause, "設定から B で一時停止へ戻る")
	m.auto_pause()
	ok(m.overlay is Pause, "パッドが抜けた時も一時停止のまま")
	_pad(JOY_BUTTON_A)
	ok(m.overlay == null, "続ける")
	# 記録の入力を流して出口へ → 結果の画面
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(B.SMOKE_REPLAY))
	m.start_stage(m.areas[0]["stages"][0])
	m.play.feed = World.decode_inputs(doc["inputs"])
	for i in 50:
		if m.play == null:
			break
		m.play._process(0.016)
	ok(m.screen is Result, "出口に着くと結果の画面")
	ok(SaveStore.new(PATH).cleared("1-1"), "結果の時に保存される")
	_pad(JOY_BUTTON_A)
	ok(m.play != null and m.play.stage_info["id"] == "1-2", "A で次の面(1-2)へ")
	_pad(JOY_BUTTON_START)
	for i in 3:
		_pad(JOY_BUTTON_DPAD_DOWN)  # 一番下の「区域選択へ」
	_pad(JOY_BUTTON_A)
	ok(m.screen is AreaSelect, "一時停止から区域選択へ")
	ok(not (m.screen as AreaSelect).buttons[1].disabled, "1-1 を出たので 1-2 が開いている")
	_free(m)
	return true


func test_key_remap_swaps_and_saves() -> bool:
	var m := _main()
	m.set_key("jump", KEY_J)
	eq(m.key_of("jump"), KEY_J, "跳ぶを J に")
	eq(m.key_of("smash"), KEY_SPACE, "J を使っていた叩くは、跳ぶの前のキー(Space)と入れ替わる")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_J
	ok(InputMap.action_has_event("jump", ev), "InputMap に入る")
	eq(SaveStore.new(PATH).data["keys"], {"jump": KEY_J, "smash": KEY_SPACE}, "保存される")
	m.reset_keys()
	eq(m.key_of("jump"), KEY_SPACE, "初めの割り当てに戻す")
	_free(m)
	return true


func test_font_has_every_string_char() -> bool:
	# 同梱の字体(tools/subset_font.py で strings.gd の文字に絞った物)に、strings.gd の全部の字がある。無ければ subset_font.py を回し直す
	eq(ProjectSettings.get_setting("gui/theme/custom_font"), "res://assets/fonts/NotoSansJP-Subset.ttf", "既定の字体は同梱の物")
	var font := load("res://assets/fonts/NotoSansJP-Subset.ttf") as Font
	ok(font != null, "字体を読める")
	if font == null:
		return true
	var re := RegEx.create_from_string("\"((?:[^\"\\\\\\n]|\\\\.)*)\"")
	var missing := {}
	var n := 0
	for m: RegExMatch in re.search_all(FileAccess.get_file_as_string("res://core/strings.gd")):
		for ch: String in m.get_string(1).c_unescape():
			n += 1
			if ch != "\n" and not font.has_char(ch.unicode_at(0)):
				missing[ch] = true
	ok(n > 500, "strings.gd の字を数えた: %d" % n)
	ok(not font.has_char("鬱".unicode_at(0)), "strings.gd に無い字は入っていない(確かめが空振りしていない)")
	eq("".join(missing.keys()), "", "字体に無い字(python tools/subset_font.py を回し直す)")
	return true


func test_whole_area1_through_screens() -> bool:
	# 区域 1 を画面ごと通す: 各面を bot の入力の列で遊び、結果の画面で A(次の面へ)。1-5 の後はボス、ボスの後は区域 2 が開く
	var m := _main()
	_pad(JOY_BUTTON_A)
	_pad(JOY_BUTTON_A)
	var stages: Array = m.areas[0]["stages"]
	for i in stages.size():
		var s: Dictionary = stages[i]
		ok(m.play != null and m.play.stage_info["id"] == s["id"], "%s を遊んでいる" % s["id"])
		if m.play == null:
			break
		var w := World.new(StageStore.load_stage(s["path"])["stage"], 1)
		m.play.feed = (Bot.play_boss(w, 120 * 180) if s["boss"] else Bot.play(w, 120 * 180))["inputs"]
		for k in 100:
			if m.play == null:
				break
			m.play._process(0.016)
		ok(m.screen is Result, "%s の結果の画面" % s["id"])
		ok(SaveStore.new(PATH).cleared(s["id"]), "%s の記録が保存される" % s["id"])
		if i < stages.size() - 1:
			eq((m.screen as Result).buttons[0].text, "次の面へ", "%s の結果の最初は「次の面へ」" % s["id"])
			_pad(JOY_BUTTON_A)
	ok(SaveStore.new(PATH).area_open(2), "ボスの面を出ると区域 2 が開く(FR-18)")
	eq((m.screen as Result).buttons.size(), 2, "ボスの後は次の面が無い(もう一度・区域選択へ)")
	_pad(JOY_BUTTON_B)
	ok(m.screen is AreaSelect, "B で区域選択へ")
	ok((m.screen as AreaSelect).buttons.all(func(b: Button) -> bool: return not b.disabled), "区域 1 の面は全部開いている")
	_free(m)
	return true


func test_result_ignores_accept_right_after() -> bool:
	var r := Result.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(r)
	r.build("1-1", {"grade": "B", "gems": 0, "gems_total": 3, "seconds": 10.0}, 120.0, {"new_best": true, "prev": {}},
		{"grade": "B", "seconds": 10.0}, true, 0, 100000)
	var got: Array = []
	r.picked.connect(func(w: String) -> void: got.append(w))
	r.focus_first()
	_pad(JOY_BUTTON_A)
	eq(got, [], "出た直後の A(跳ぶの連打)では押さない")
	r._accept_at = 0
	_pad(JOY_BUTTON_A)
	eq(got, ["next"], "待った後は押せる")
	r.get_parent().remove_child(r)
	r.free()
	return true


func test_key_remap_by_buttons() -> bool:
	var m := _main()
	_pad(JOY_BUTTON_DPAD_DOWN)
	_pad(JOY_BUTTON_A)  # 設定
	var st: Settings = m.screen
	for i in 3:
		_pad(JOY_BUTTON_DPAD_DOWN)  # 揺れ → 光 → キーの割り当て
	_pad(JOY_BUTTON_A)
	ok(st.keys_page, "キーの割り当ての頁へ")
	_key(KEY_ENTER)  # 最初の動作(左へ歩く)のボタン
	eq(st.waiting, "move_left", "キーを待つ")
	_key(KEY_K)
	eq(m.key_of("move_left"), KEY_K, "次に押したキーが割り当たる")
	eq(st.waiting, "", "待ちが終わる")
	_key(KEY_ENTER)
	_key(KEY_ESCAPE)
	eq(m.key_of("move_left"), KEY_K, "Esc はやめる(変えない)")
	_pad(JOY_BUTTON_B)
	ok(not st.keys_page, "B で設定の頁へ戻る")
	_free(m)
	return true


func test_unreadable_stage_goes_back_with_reason() -> bool:
	var m := _main()
	m.start_stage({"id": "9-9", "path": "res://data/stages/9/9.json", "boss": false})
	ok(m.play == null and m.screen is AreaSelect, "読めない面は遊ばず区域選択へ戻る(§10)")
	var texts: Array = m.screen.get_children().filter(func(c: Node) -> bool: return c is Label).map(func(l: Label) -> String: return l.text)
	ok(texts.any(func(t: String) -> bool: return t.begins_with("面を読めない")), "理由を出す")
	_free(m)
	return true


func _labels(c: Node) -> Array:
	return c.get_children().filter(func(n: Node) -> bool: return n is Label).map(func(l: Label) -> String: return l.text)


func test_area_select_pages_with_pad_and_keys() -> bool:
	# 区域 1・2 が開いた保存: 開いている一番後ろの区域(2)の頁から。左右(十字キー・矢印)で頁を替え、閉じた区域は押せない
	var m := _main()
	m.store.data["areas"] = [1, 2]
	m.show_area_select()
	var a: AreaSelect = m.screen
	eq(a.page, 1, "開いている一番後ろの区域の頁")
	eq(a.focused_id(), "2-1", "区域 2 の最初の面にフォーカス")
	ok(_labels(a).any(func(t: String) -> bool: return t.contains(S.AREA_NAMES[2])), "区域 2 の名前を出す")
	_pad(JOY_BUTTON_DPAD_LEFT)
	a = m.screen
	eq(a.page, 0, "左で区域 1 の頁")
	eq(a.focused_id(), "1-1", "区域 1 の開いた面にフォーカス")
	_key(KEY_RIGHT)
	_key(KEY_RIGHT)
	eq(a.page, 2, "右 2 回で区域 3 の頁")
	ok(a.buttons.all(func(b: Button) -> bool: return b.disabled), "閉じた区域の面は押せない")
	ok(a.back_button.has_focus(), "押せる面が無ければ「戻る」にフォーカス")
	ok(_labels(a).any(func(t: String) -> bool: return t.contains(S.AREA_LOCKED)), "閉じている事を出す")
	eq(a.buttons[-1].text.contains(S.BOSS_NAMES[3]), true, "ボスの名前を出す")
	_pad(JOY_BUTTON_DPAD_RIGHT)
	_pad(JOY_BUTTON_DPAD_RIGHT)
	eq(a.page, 0, "区域 4 の次は区域 1 へ回る")
	# 左スティック: 倒している間に動きが何度来ても 1 頁だけ。戻してからもう一度倒すと次の頁
	for v: float in [0.6, 0.8, 1.0, 0.0, 0.7, 0.9, 0.0]:
		var mo := InputEventJoypadMotion.new()
		mo.axis = JOY_AXIS_LEFT_X
		mo.axis_value = v
		(Engine.get_main_loop() as SceneTree).root.push_input(mo)
	eq(a.page, 2, "スティックを 2 回倒すと 2 頁だけ進む")
	_pad(JOY_BUTTON_B)
	ok(m.screen is Title, "B でタイトルへ")
	_free(m)
	return true


func test_last_boss_opens_nothing_and_says_all_done() -> bool:
	# 4-B を出ても区域 5 は開かず(並びに無い)、「全部の区域を通った」と出る。結果の画面から区域選択へ戻ると区域 4 の頁
	var m := _main()
	var info: Dictionary = m.areas[3]["stages"][-1]
	m.start_stage(info)
	var w := World.new(StageStore.load_stage(info["path"])["stage"], 1)
	m.play.feed = Bot.play_boss(w, 120 * 180)["inputs"]
	for k in 200:
		if m.play == null:
			break
		m.play._process(0.016)
	ok(m.screen is Result, "4-B の結果の画面")
	ok(not 5 in SaveStore.new(PATH).data["areas"], "区域 5 は開かない")
	ok(_labels(m.screen).any(func(t: String) -> bool: return t.contains(S.RESULT_ALL)), "全部の区域を通ったと出る")
	_pad(JOY_BUTTON_B)
	ok(m.screen is AreaSelect and (m.screen as AreaSelect).page == 3, "区域選択の区域 4 の頁へ戻る")
	_free(m)
	return true
