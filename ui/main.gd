# Phase 2 の画面: 1-1(区間 1〜4 と、Phase 2 の物を 1 つずつ見せる区間 5〜)を遊ぶ。経った時間ぶん world.step() を回し、events と snapshot を描くだけ。
# マス目は最初とやり直し(respawn)で grid_dump()、その後は tile_changed で TileMapLayer に写す(INV-2)。揺れ・白い光・破片・音は events を見て出す。
# --smoke: 記録した入力の列(data/replays/1-1.json)を時計を待たずに流し、Phase 1・2 の events が出て出口に着き、絵のマス目が core と同じなら SMOKE_OK。
extends Node2D

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const World := preload("res://core/world.gd")
const StageStore := preload("res://core/stage_store.gd")
const Sprites := preload("res://ui/sprites.gd")
const Actor := preload("res://ui/actor.gd")
const StageView := preload("res://ui/stage_view.gd")
const ChunkView := preload("res://ui/chunk_view.gd")
const FieldView := preload("res://ui/field_view.gd")
const Debris := preload("res://ui/debris.gd")
const Fx := preload("res://ui/fx.gd")
const Sfx := preload("res://audio/sfx.gd")
const SHEET_ANIMS := {"run": "run", "smash": "smash"}  # これ以外の動き(跳ぶ・溜め・当たった)はまだ待機の絵
# events → 鳴らす音(smash・tile_changed・chunk_land は下で別に決める)
const SOUNDS := {"enemy_hit": "hit", "tile_broken": "break", "chunk_warn": "warn", "crush": "crush", "hurt": "hurt", "explode": "explode",
	"shot": "shot", "throw": "throw", "enemy_warn": "tell", "gem": "gem", "checkpoint": "checkpoint", "enemy_block": "clank"}
# --smoke で、これが 1 回以上出ていないと SMOKE_OK にしない(Phase 1 と 2 の物)
const SMOKE_NEED := ["tile_broken", "chunk_warn", "chunk_fall", "chunk_land", "crush", "hurt", "enemy_warn", "shot", "throw", "explode",
	"gem", "checkpoint", "respawn", "enemy_down", "stage_clear"]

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

var world: World
var stage_view: StageView
var chunk_view: ChunkView
var field_view: FieldView
var debris: Debris
var actor: Actor
var camera: Camera2D
var hud: Label
var message: Label
var fx := Fx.new()
var sfx: Sfx
var smoke := false
var counts := {}  # events の種類 → 数(smoke が見る)
var kinds_down := {}  # 倒した敵の種類 → 数(smoke が見る)
var _acc := 0.0
var _replay: Array = []
var _replay_i := 0
var _restart_held := 0.0
var _enemy_rects := {}
var _charge_full := false
var _note_until := 0  # チェックポイントの文字を出しておく時刻(ms)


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


func _ready() -> void:
	register_inputs()
	var args := Array(OS.get_cmdline_user_args()) + Array(OS.get_cmdline_args())
	smoke = "--smoke" in args
	for arg: String in args:
		if arg.begins_with("--shake="):
			fx.shake_scale = clampf(float(arg.get_slice("=", 1)), 0.0, 1.0)
		elif arg == "--flash=0":
			fx.flash_on = false
	stage_view = StageView.new()
	add_child(stage_view)
	chunk_view = ChunkView.new()
	add_child(chunk_view)
	debris = Debris.new()
	add_child(debris)
	field_view = FieldView.new()  # 出口・物・敵・光。自分より奥に描く
	field_view.fx = fx
	field_view.stage_view = stage_view
	add_child(field_view)
	actor = Actor.new()
	add_child(actor)
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	sfx = Sfx.new()
	add_child(sfx)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = _label(layer, Vector2(24, 16), 26, HORIZONTAL_ALIGNMENT_LEFT)
	message = _label(layer, Vector2(0, 260), 44, HORIZONTAL_ALIGNMENT_CENTER)
	var sheet := Sprites.load_sheet("player")
	if sheet.is_empty():
		message.text = S.SHEET_MISSING
	else:
		actor.setup(sheet, "idle", 1)
	if smoke:
		var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(B.PHASE1_REPLAY))
		if typeof(doc) == TYPE_DICTIONARY:
			_replay = World.decode_inputs(doc["inputs"])
	_start()


func _label(parent: Node, pos: Vector2, size: int, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = Vector2(1280 - pos.x, size * 4.5)
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l


## 1-1 を最初から(出口に着いた後の restart の長押し)。倒れた時と、遊んでいる間の restart は core がチェックポイントへ戻す。
func _start() -> void:
	var r := StageStore.load_stage(B.PHASE1_STAGE)
	if not r["ok"]:
		message.text = S.STAGE_ERROR % r["error"]
		world = null
		if smoke:
			print("SMOKE stage_error=%s" % r["error"])
			get_tree().quit(1)
		return
	world = World.new(r["stage"], 1)
	stage_view.load_dump(world.grid_dump())
	field_view.exit_cell = world.exit_cell
	message.text = ""
	_acc = 0.0
	_restart_held = 0.0
	_draw_snapshot()


func _input_now() -> Dictionary:
	return {
		"x": int(Input.is_action_pressed("move_right")) - int(Input.is_action_pressed("move_left")),
		"up": Input.is_action_pressed("aim_up"), "down": Input.is_action_pressed("aim_down"),
		"jump": Input.is_action_pressed("jump"), "smash": Input.is_action_pressed("smash"), "restart": Input.is_action_pressed("restart"),
	}


func _process(delta: float) -> void:
	if world == null:
		return
	if smoke:
		for i in B.SMOKE_STEPS_PER_FRAME:
			if _replay_i >= _replay.size():
				break
			_step(_replay[_replay_i])
			_replay_i += 1
		_draw_snapshot()
		if _replay_i >= _replay.size():
			_smoke_end()
		return
	_acc += delta
	var n := mini(int(_acc * B.TICK_HZ), B.MAX_STEPS_PER_FRAME)
	_acc = minf(_acc - float(n) / B.TICK_HZ, 1.0 / B.TICK_HZ)  # 遅れた分は捨てる(1 フレームの上限)
	var inp := _input_now()
	for i in n:
		_step(inp)
	if world.state() == "clear":
		_restart_held = _restart_held + delta if inp["restart"] else 0.0
		if _restart_held >= float(B.RESTART_HOLD_TICKS) / B.TICK_HZ:
			_start()
			return
	_draw_snapshot()


func _step(inp: Dictionary) -> void:
	world.step(inp)
	var now := Time.get_ticks_msec()
	for e: Dictionary in world.events():
		var type: String = e["type"]
		counts[type] = int(counts.get(type, 0)) + 1
		if type == "enemy_down":
			kinds_down[e["kind"]] = int(kinds_down.get(e["kind"], 0)) + 1
		elif type == "respawn":
			stage_view.load_dump(world.grid_dump())  # 地形を巻き戻した(FR-15)。全部を写し直す
		elif type == "checkpoint":
			_note_until = now + B.CHECKPOINT_NOTE_MS
		stage_view.apply(e)
		fx.on_event(e, now, _enemy_rects)
		_sound_and_debris(e)
		if type == "smash" and actor.sprite_frames != null:
			actor.show_anim("smash", world.player.facing, true)


func _sound_and_debris(e: Dictionary) -> void:
	match e["type"]:
		"smash":
			if not e["hit"]:
				sfx.play("clank")
		"tile_changed":
			if int(e["damage"]) > 0:
				sfx.play("hit")
		"chunk_land":
			sfx.play("land", minf(e["size"] * B.LAND_DB_PER_CELL, B.LAND_DB_MAX) - B.LAND_DB_MAX)
		var type:
			if SOUNDS.has(type):
				sfx.play(SOUNDS[type])
	if e["type"] == "tile_broken":
		debris.burst(Vector2(e["x"], e["y"]), int(e["mat"]))


func _draw_snapshot() -> void:
	var snap := world.snapshot()
	var p: Dictionary = snap["player"]
	_enemy_rects.clear()
	for e: Dictionary in snap["enemies"]:
		var ep: Vector2 = e["pos"]
		var sz: Vector2 = B.ENEMY_SIZE[e["kind"]]
		_enemy_rects[e["id"]] = Rect2(ep.x - sz.x / 2.0, ep.y - sz.y, sz.x, sz.y)
	var full := int(p["charge"]) > B.CHARGE_TICKS
	if full and not _charge_full:
		sfx.play("charge")
	_charge_full = full
	chunk_view.show_chunks(snap["chunks"], snap["tick"])
	field_view.show_snapshot(snap)
	if actor.sprite_frames != null:
		actor.position = p["pos"]
		if p["anim"] != "smash" or actor.animation != "smash":
			actor.show_anim(SHEET_ANIMS.get(p["anim"], "idle"), p["facing"])
		actor.modulate.a = 0.4 if int(p["invuln"]) > 0 and (int(snap["tick"]) / 6) % 2 == 0 else 1.0
	var total: int = snap["gems_total"]
	hud.text = S.HUD % [p["hp"], B.PLAYER_HP, total - int(snap["gems_left"]), total]
	var now := Time.get_ticks_msec()
	if world.state() == "down":
		message.text = S.DOWN
	elif world.state() == "clear":
		var c := world.clear_info
		message.text = S.CLEAR % [c["grade"], c["gems"], c["gems_total"], c["seconds"]]
	else:
		message.text = S.CHECKPOINT if now < _note_until else ""
	fx.update(now)
	var view := get_viewport_rect().size
	var t := float(B.TILE_PX)
	var pos: Vector2 = p["pos"]
	camera.position = Vector2(clampf(pos.x, view.x / 2.0, world.grid.w * t - view.x / 2.0),
		clampf(pos.y - t, view.y / 2.0, maxf(view.y / 2.0, world.grid.h * t - view.y / 2.0)))
	camera.offset = fx.shake_offset(now)


func _smoke_end() -> void:
	var bad := 0
	for y in world.grid.h:
		for x in world.grid.w:
			if stage_view.shown_mat(Vector2i(x, y)) != world.grid.mat(x, y):
				bad += 1
	var missing: Array = SMOKE_NEED.filter(func(k: String) -> bool: return int(counts.get(k, 0)) == 0)
	var kinds: Array = kinds_down.keys()
	kinds.sort()
	var ok: bool = world.state() == "clear" and missing.is_empty() and bad == 0 and debris.spawned > 0 and sfx.played > 0
	var parts: Array = []
	for k: String in SMOKE_NEED:
		parts.append("%s=%d" % [k, int(counts.get(k, 0))])
	print("SMOKE state=%s ticks=%d grade=%s %s kinds_down=%s debris=%d sfx=%d tiles_mismatch=%d" % [world.state(), world.tick,
		world.clear_info.get("grade", "-"), " ".join(parts), ",".join(kinds), debris.spawned, sfx.played, bad])
	if not missing.is_empty():
		print("SMOKE missing=%s" % ",".join(missing))
	if ok:
		print("SMOKE_OK")
	get_tree().quit(0 if ok else 1)
