# 画面の切り替え(仕様書 §2): タイトル → 区域選択 → 面(ui/play.gd)→ 結果、設定と一時停止。保存(save/save_store.gd)を持ち、設定をその場で効かせる。
# 入力: 動作名(§9.1)をキーボードとパッドで登録し、パッドの A・B を ui_accept・ui_cancel に足す(Space は跳ぶなので ui_accept から外す)。
# 窓のフォーカスが外れた時・パッドが抜けた時は、遊んでいる面を一時停止にする(FR-19)。
# --smoke: 専用の保存で、パッドとキーの入力を流してタイトル → 区域選択 → 1-1(記録した入力の列。途中で一時停止)→ 結果 → 1-B → 結果 → 区域選択(区域 2 の頁)→
# 2-1 → … → 4-B と進め(balance の SMOKE_STAGES)、どの面も保存がディスクにあり(ボスの後は次の区域が開く)、決まった events が出て、区域の曲が鳴り、
# 絵のマス目が core と同じなら SMOKE_OK。並びの面が 1 つでも読めなければ失敗(exe に入っていない png も見つける)。
extends Node

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const World := preload("res://core/world.gd")
const StageStore := preload("res://core/stage_store.gd")
const SaveStore := preload("res://save/save_store.gd")
const Sfx := preload("res://audio/sfx.gd")
const Bgm := preload("res://audio/bgm.gd")
const Play := preload("res://ui/play.gd")
const Title := preload("res://ui/title.gd")
const AreaSelect := preload("res://ui/area_select.gd")
const Result := preload("res://ui/result.gd")
const Settings := preload("res://ui/settings.gd")
const Pause := preload("res://ui/pause.gd")
# --smoke で、これが 1 回以上出ていないと SMOKE_OK にしない(1-1・区域 2〜4 の最初の面・ボスの面。敵と物は tests/test_replay.gd が全部の面で見る)
const SMOKE_NEED := ["tile_broken", "chunk_warn", "chunk_fall", "chunk_land", "crush", "gem", "checkpoint", "respawn", "enemy_down", "stage_clear"]
const SMOKE_NEED_FIRST := ["tile_broken", "chunk_warn", "chunk_fall", "checkpoint", "enemy_down", "stage_clear"]
const SMOKE_NEED_BOSS := ["boss_bump", "chunk_warn", "chunk_fall", "boss_hit", "refill", "enemy_down", "stage_clear"]

# 動作名 → [キー, ゲームパッドのボタン, 軸, 軸の向き](仕様書 §9.1。軸が無い物は -1)
const ACTIONS := {
	"move_left": [KEY_A, JOY_BUTTON_DPAD_LEFT, JOY_AXIS_LEFT_X, -1.0],
	"move_right": [KEY_D, JOY_BUTTON_DPAD_RIGHT, JOY_AXIS_LEFT_X, 1.0],
	"aim_up": [KEY_W, JOY_BUTTON_DPAD_UP, JOY_AXIS_LEFT_Y, -1.0],
	"aim_down": [KEY_S, JOY_BUTTON_DPAD_DOWN, JOY_AXIS_LEFT_Y, 1.0],
	"jump": [KEY_SPACE, JOY_BUTTON_A, -1, 0.0],
	"smash": [KEY_J, JOY_BUTTON_X, -1, 0.0],
	"restart": [KEY_R, JOY_BUTTON_BACK, -1, 0.0],
	"pause": [KEY_ESCAPE, JOY_BUTTON_START, -1, 0.0],
}

var save_path := B.SAVE_PATH  # テストは木に入れる前に変える
var result_delay_ms := B.RESULT_INPUT_DELAY_MS  # テストと smoke は 0
var store: SaveStore
var sfx: Sfx
var bgm: Bgm
var smoke := false
var play: Play  # 遊んでいる面(無ければ null)
var screen: Control  # 今の画面(タイトル・区域選択・結果。遊んでいる間は null)
var overlay: Control  # 一時停止と、その上の設定
var areas: Array = []
var gems_total := {}  # 面の id → 宝石の数
var arg_shake := -1.0  # 起動引数 --shake= / --flash=0(設定より先に効く)
var arg_flash := true
var _ui: CanvasLayer
var _smoke_step := 0
var _smoke_replays := {}  # 面の id → 入力の列
var _smoke_line := ""
var _smoke_lines: Array = []
var _smoke_paused := false


static func register_inputs() -> void:
	for action: String in ACTIONS:
		if InputMap.has_action(action):
			continue
		var a: Array = ACTIONS[action]
		InputMap.add_action(action, 0.5)
		var k := InputEventKey.new()
		k.physical_keycode = a[0]
		InputMap.action_add_event(action, k)
		var b := InputEventJoypadButton.new()
		b.button_index = a[1]
		InputMap.action_add_event(action, b)
		if int(a[2]) >= 0:
			var m := InputEventJoypadMotion.new()
			m.axis = a[2]
			m.axis_value = a[3]
			InputMap.action_add_event(action, m)
	# 画面の決定・戻るをパッドでも(Godot 4.7 の既定は Enter・Space と Esc だけ)。Space は跳ぶので、結果の画面を跳ぶ連打で押さないよう外す
	for pair: Array in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		if not InputMap.action_get_events(pair[0]).any(func(e: InputEvent) -> bool: return e is InputEventJoypadButton):
			var b := InputEventJoypadButton.new()
			b.button_index = pair[1]
			InputMap.action_add_event(pair[0], b)
	for e: InputEvent in InputMap.action_get_events("ui_accept"):
		if e is InputEventKey and ((e as InputEventKey).keycode == KEY_SPACE or (e as InputEventKey).physical_keycode == KEY_SPACE):
			InputMap.action_erase_event("ui_accept", e)


func _ready() -> void:
	register_inputs()
	var args := Array(OS.get_cmdline_user_args()) + Array(OS.get_cmdline_args())
	smoke = "--smoke" in args
	for arg: String in args:
		if arg.begins_with("--shake="):
			arg_shake = clampf(float(arg.get_slice("=", 1)), 0.0, 1.0)
		elif arg == "--flash=0":
			arg_flash = false
	if smoke:
		save_path = B.SMOKE_SAVE_PATH
		result_delay_ms = 0
		for p: String in [save_path, save_path.get_basename() + ".broken.json"]:
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
		for id: String in B.SMOKE_STAGES:
			var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(B.SMOKE_REPLAY_DIR.path_join(id + ".json")))
			if typeof(doc) == TYPE_DICTIONARY:
				_smoke_replays[id] = World.decode_inputs(doc["inputs"])
	store = SaveStore.new(save_path)
	areas = StageStore.areas()
	for a: Dictionary in areas:
		for s: Dictionary in a["stages"]:
			var r := StageStore.load_stage(s["path"])
			gems_total[s["id"]] = r["stage"].get("gems_total", 0) if r["ok"] else 0
			if smoke and not r["ok"]:
				print("SMOKE stage_load=%s %s" % [s["id"], r["error"]])
				get_tree().quit(1)
	sfx = Sfx.new()
	add_child(sfx)
	bgm = Bgm.new()
	add_child(bgm)
	_ui = CanvasLayer.new()
	_ui.layer = 10
	add_child(_ui)
	apply_keys()
	apply_settings()
	Input.joy_connection_changed.connect(func(_device: int, connected: bool) -> void:
		if not connected:
			auto_pause())
	show_title()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		auto_pause()


## フォーカスが外れた・パッドが抜けた(FR-19)。遊んでいる間だけ止める。smoke では止めない(窓なしの起動で外れることがある)。
func auto_pause() -> void:
	if not smoke and play != null and overlay == null and play.world != null and play.world.state() == "play":
		show_pause()


# --- 設定 ---

func apply_settings() -> void:
	var st := store.settings()
	var v: float = B.VOLUME_STEPS[int(st["volume"])]
	AudioServer.set_bus_mute(0, v <= 0.0)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(v, 0.0001)))
	if play != null:
		play.fx.shake_scale = shake_scale()
		play.fx.flash_on = flash_on()


func shake_scale() -> float:
	return arg_shake if arg_shake >= 0.0 else float(B.SHAKE_STEPS[int(store.settings()["shake"])])


func flash_on() -> bool:
	return arg_flash and bool(store.settings()["flash"])


func key_of(action: String) -> int:
	return int(store.data["keys"].get(action, ACTIONS[action][0]))


## 保存のキーを InputMap に入れる(キーボードの事だけ。パッドはそのまま)。
func apply_keys() -> void:
	for action: String in B.REMAP_ACTIONS:
		for e: InputEvent in InputMap.action_get_events(action):
			if e is InputEventKey:
				InputMap.action_erase_event(action, e)
		var k := InputEventKey.new()
		k.physical_keycode = key_of(action) as Key
		InputMap.action_add_event(action, k)


## action に key を割り当てる。他の動作が同じキーなら、その動作に action の前のキーを渡す(入れ替え)。
func set_key(action: String, key: int) -> void:
	var old := key_of(action)
	for other: String in B.REMAP_ACTIONS:
		if other != action and key_of(other) == key:
			store.data["keys"][other] = old
	store.set_key(action, key)
	apply_keys()


func reset_keys() -> void:
	store.clear_keys()
	apply_keys()


func key_label(action: String) -> String:
	return OS.get_keycode_string(key_of(action) as Key)


# --- 画面 ---

func _set_screen(c: Control) -> void:
	if screen != null:
		screen.queue_free()
		_ui.remove_child(screen)
	screen = c
	if c != null:
		_ui.add_child(c)
		c.call("focus_first")


func _close_overlay() -> void:
	if overlay != null:
		_ui.remove_child(overlay)
		overlay.queue_free()
		overlay = null


func _end_play() -> void:
	_close_overlay()
	if play != null:
		remove_child(play)
		play.queue_free()
		play = null


func show_title() -> void:
	_end_play()
	bgm.stop()
	var t := Title.new()
	t.build(store.load_failed, str(ProjectSettings.get_setting("application/config/version", "")))
	t.chosen.connect(_on_title)
	_set_screen(t)


func _on_title(what: String) -> void:
	match what:
		"start":
			show_area_select()
		"settings":
			show_settings(false)
		"quit":
			get_tree().quit()


func show_area_select(focus_id: String = "", error: String = "") -> void:
	_end_play()
	bgm.stop()
	var a := AreaSelect.new()
	a.build(store, areas, gems_total, focus_id, error)
	a.picked.connect(start_stage)
	a.back.connect(show_title)
	_set_screen(a)


## 設定。from_pause なら一時停止の上に出し、戻ると一時停止へ。そうでなければタイトルへ戻る。
func show_settings(from_pause: bool) -> void:
	var s := Settings.new()
	s.build(store, key_label, set_key, reset_keys)
	s.changed.connect(apply_settings)
	if from_pause:
		_close_overlay()
		overlay = s
		_ui.add_child(s)
		s.back.connect(show_pause)
	else:
		s.back.connect(show_title)
		_set_screen(s)
	s.focus_first()


func start_stage(info: Dictionary) -> void:
	_set_screen(null)
	_end_play()
	play = Play.new()
	play.sfx = sfx
	add_child(play)
	var err := play.start(info)
	if err != "":
		_end_play()
		show_area_select(info["id"], S.STAGE_ERROR % err)
		if smoke:
			print("SMOKE stage_error=%s" % err)
			get_tree().quit(1)
		return
	apply_settings()
	bgm.play_area(area_of(info["id"]))  # 区域の曲(同じ区域の次の面・やり直しでは鳴らし直さない)
	if smoke:
		play.feed = _smoke_replays.get(info["id"], [])
		if info["boss"]:
			play.feed_rate = B.SMOKE_BOSS_STEPS_PER_FRAME
	play.cleared.connect(func(info2: Dictionary) -> void: _on_cleared(info, info2))


func show_pause() -> void:
	if play == null:
		return
	_close_overlay()
	play.running = false
	var p := Pause.new()
	p.build()
	p.picked.connect(_on_pause)
	overlay = p
	_ui.add_child(p)
	p.focus_first()


func _on_pause(what: String) -> void:
	match what:
		"resume":
			_close_overlay()
			play.running = true
		"retry":
			start_stage(play.stage_info)
		"settings":
			show_settings(true)
		"area":
			show_area_select(play.stage_info["id"])


func _unhandled_input(ev: InputEvent) -> void:
	if play != null and overlay == null and ev.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		show_pause()


## 面の id の並びの中身 {id, path, boss}(無ければ空)。
func _stage_info(stage_id: String) -> Dictionary:
	for a: Dictionary in areas:
		for s: Dictionary in a["stages"]:
			if s["id"] == stage_id:
				return s
	return {}


## 面の id の区域の番号(並びに無ければ 0)。
func area_of(stage_id: String) -> int:
	for a: Dictionary in areas:
		for s: Dictionary in a["stages"]:
			if s["id"] == stage_id:
				return a["id"]
	return 0


## 面を出た: 保存して結果の画面へ。
func _on_cleared(info: Dictionary, clear: Dictionary) -> void:
	var stages: Array = []
	var area := 0
	for a: Dictionary in areas:
		for s: Dictionary in a["stages"]:
			if s["id"] == info["id"]:
				stages = a["stages"]
				area = a["id"]
	var next_area := area + 1 if info["boss"] and areas.any(func(a: Dictionary) -> bool: return a["id"] == area + 1) else 0
	var opened := next_area > 0 and not store.area_open(next_area)
	var end_note := ""
	if info["boss"]:
		end_note = S.RESULT_LAST % area if next_area > 0 else S.RESULT_ALL
	var rec := store.record_clear(info["id"], clear["grade"], clear["seconds"], play.world.gems_taken, next_area)
	var idx := stages.find(info)
	var next: Dictionary = stages[idx + 1] if idx >= 0 and idx + 1 < stages.size() else {}
	var par: float = play.world.stage.get("par_seconds", 0.0)
	if smoke:
		_smoke_check(clear)
	_end_play()
	var r := Result.new()
	r.build(info["id"], clear, par, rec, store.record(info["id"]), not next.is_empty(), next_area if opened else 0, result_delay_ms, end_note)
	r.picked.connect(func(what: String) -> void: _on_result(what, info, next))
	_set_screen(r)


func _on_result(what: String, info: Dictionary, next: Dictionary) -> void:
	match what:
		"next":
			start_stage(next)
		"again":
			start_stage(info)
		"area":
			show_area_select(info["id"])


# --- smoke(窓なし。入力を流して画面を進める) ---

func _process(_delta: float) -> void:
	if not smoke:
		return
	_smoke_step += 1
	if screen is Title and _smoke_step > 2:
		_push_pad(JOY_BUTTON_A)  # はじめる(パッドの A)
	elif screen is AreaSelect:
		var want: String = B.SMOKE_STAGES[mini(_smoke_lines.size(), B.SMOKE_STAGES.size() - 1)]
		if (screen as AreaSelect).focused_id() != want:  # 次に遊ぶ面が開いていて、選ばれている(区域の解放)
			print("SMOKE area_select want=%s focused=%s" % [want, (screen as AreaSelect).focused_id()])
			get_tree().quit(1)
			return
		_push_key(KEY_ENTER)  # キーの Enter で決める
	elif play != null and play.world != null and not _smoke_paused and play.world.tick > 300:
		_smoke_paused = true
		_push_pad(JOY_BUTTON_START)  # 一時停止 → B で続ける
		if not overlay is Pause:
			print("SMOKE pause_failed")
			get_tree().quit(1)
			return
		_push_pad(JOY_BUTTON_B)
		if overlay != null or not play.running:
			print("SMOKE resume_failed")
			get_tree().quit(1)
	elif screen is Result:
		var saved: Variant = SaveStore.parse(FileAccess.get_file_as_string(save_path)) if FileAccess.file_exists(save_path) else null
		var n := _smoke_lines.size()
		var id: String = B.SMOKE_STAGES[n]
		var ok_save: bool = saved != null and saved["stages"].has(id) and saved["stages"][id]["grade"] != ""
		var area := area_of(id)
		if id.ends_with("-B") and area < areas.size():
			ok_save = ok_save and (area + 1) in saved["areas"]  # ボスの面を出ると次の区域が開く
		_smoke_lines.append(_smoke_line + " saved=%s" % ok_save)
		print(_smoke_lines[-1])
		if not (_smoke_line.ends_with("ok") and ok_save):
			get_tree().quit(1)
		elif n + 1 >= B.SMOKE_STAGES.size():
			print("SMOKE_OK areas=%s" % [saved["areas"]])
			get_tree().quit(0)
		elif area_of(B.SMOKE_STAGES[n + 1]) == area:
			start_stage(_stage_info(B.SMOKE_STAGES[n + 1]))  # 同じ区域のボスの面(1 フレーム 30 tick で、ボスの絵と出口の格子を描く)
		else:
			(screen as Result).picked.emit("area")  # 結果の画面の「区域選択へ」(ボスの区域の頁)→ 右で次の区域の頁へ(開いた最初の面が選ばれる)
			_push_pad(JOY_BUTTON_DPAD_RIGHT)
	elif _smoke_step > 20000:
		print("SMOKE stuck screen=%s" % [screen])
		get_tree().quit(1)


func _push_pad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = button
		e.pressed = pressed
		get_viewport().push_input(e)


func _push_key(key: Key) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = key
		e.physical_keycode = key
		e.pressed = pressed
		get_viewport().push_input(e)


## 結果の画面に移る前に、遊んだ面を見る(絵のマス目が core と同じか・決まった events が出たか)。
func _smoke_check(clear: Dictionary) -> void:
	var w := play.world
	var bad := 0
	for y in w.grid.h:
		for x in w.grid.w:
			if play.stage_view.shown_mat(Vector2i(x, y)) != w.grid.mat(x, y):
				bad += 1
	var need: Array = SMOKE_NEED_BOSS if play.stage_info["boss"] else (SMOKE_NEED if play.stage_info["id"] == "1-1" else SMOKE_NEED_FIRST)
	var missing: Array = need.filter(func(k: String) -> bool: return int(play.counts.get(k, 0)) == 0)
	var parts: Array = []
	for k: String in need:
		parts.append("%s=%d" % [k, int(play.counts.get(k, 0))])
	var song_ok: bool = bgm.track == "area%d" % area_of(play.stage_info["id"]) and bgm.player.stream != null
	var ok: bool = missing.is_empty() and bad == 0 and play.debris.spawned > 0 and sfx.played > 0 and _smoke_paused and song_ok
	_smoke_line = "SMOKE screens=title,area,play,pause,result stages=%d stage=%s ticks=%d grade=%s %s debris=%d sfx=%d bgm=%s tiles_mismatch=%d missing=%s %s" % [
		gems_total.size(), play.stage_info["id"], w.tick, clear["grade"], " ".join(parts), play.debris.spawned, sfx.played, bgm.track, bad, ",".join(missing),
		"ok" if ok else "ng"]
