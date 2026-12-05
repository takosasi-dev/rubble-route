# Phase 1 の画面: 1-1(区間 1〜4)を遊ぶ。経った時間ぶん world.step() を回し(1 フレームの上限 MAX_STEPS_PER_FRAME)、events と snapshot を描くだけ。
# マス目は最初に grid_dump()、その後は tile_changed で TileMapLayer に写す(INV-2)。揺れ・白い光・破片・音は events を見て出す。
# --smoke: 記録した入力の列(data/replays/1-1.json)を時計を待たずに流し、塊が落ちて敵を潰し出口に着き、絵のマス目が core と同じなら SMOKE_OK。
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
const SHEET_ANIMS := {"run": "run", "smash": "smash"}  # これ以外の動き(跳ぶ・溜め・当たった)は Phase 1 では待機の絵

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
var _acc := 0.0
var _replay: Array = []
var _replay_i := 0
var _restart_held := 0.0
var _down_for := 0.0
var _enemy_rects := {}
var _charge_full := false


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
	field_view = FieldView.new()  # 出口・敵・光。自分より奥に描く
	field_view.fx = fx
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
	message = _label(layer, Vector2(0, 300), 48, HORIZONTAL_ALIGNMENT_CENTER)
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
	l.size = Vector2(1280 - pos.x, size * 1.5)
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l


## 1-1 を最初から(restart の長押しと、体力 0 の後。チェックポイントは Phase 2)。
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
	_down_for = 0.0
	_acc = 0.0
	_draw_snapshot()


func _input_now() -> Dictionary:
	return {
		"x": int(Input.is_action_pressed("move_right")) - int(Input.is_action_pressed("move_left")),
		"up": Input.is_action_pressed("aim_up"), "down": Input.is_action_pressed("aim_down"),
		"jump": Input.is_action_pressed("jump"), "smash": Input.is_action_pressed("smash"),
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
	_restart_held = _restart_held + delta if Input.is_action_pressed("restart") else 0.0
	if world.state() == "down":
		_down_for += delta
		message.text = S.DOWN
	elif world.state() == "clear":
		message.text = S.CLEAR
	if _restart_held >= B.RESTART_HOLD_SECONDS or _down_for >= B.DOWN_RESTART_SECONDS:
		_restart_held = 0.0
		_start()
		return
	_draw_snapshot()


func _step(inp: Dictionary) -> void:
	world.step(inp)
	var now := Time.get_ticks_msec()
	for e: Dictionary in world.events():
		counts[e["type"]] = int(counts.get(e["type"], 0)) + 1
		stage_view.apply(e)
		fx.on_event(e, now, _enemy_rects)
		_sound_and_debris(e)
		if e["type"] == "smash" and actor.sprite_frames != null:
			actor.show_anim("smash", world.player.facing, true)


func _sound_and_debris(e: Dictionary) -> void:
	match e["type"]:
		"smash":
			if not e["hit"]:
				sfx.play("clank")
		"tile_changed":
			if int(e["damage"]) > 0:
				sfx.play("hit")
		"enemy_hit":
			sfx.play("hit")
		"tile_broken":
			sfx.play("break")
			debris.burst(Vector2(e["x"], e["y"]), int(e["mat"]))
		"chunk_warn":
			sfx.play("warn")
		"chunk_land":
			sfx.play("land", minf(e["size"] * B.LAND_DB_PER_CELL, B.LAND_DB_MAX) - B.LAND_DB_MAX)
		"crush":
			sfx.play("crush")
		"hurt":
			sfx.play("hurt")


func _draw_snapshot() -> void:
	var snap := world.snapshot()
	var p: Dictionary = snap["player"]
	_enemy_rects.clear()
	for e: Dictionary in snap["enemies"]:
		var ep: Vector2 = e["pos"]
		_enemy_rects[e["id"]] = Rect2(ep.x - B.WALKER_W / 2.0, ep.y - B.WALKER_H, B.WALKER_W, B.WALKER_H)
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
	hud.text = S.HUD_HP % [p["hp"], B.PLAYER_HP]
	var now := Time.get_ticks_msec()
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
	var c := func(k: String) -> int: return int(counts.get(k, 0))
	var ok: bool = world.state() == "clear" and c.call("crush") >= 1 and c.call("chunk_land") >= 2 and c.call("tile_broken") >= 10 \
		and bad == 0 and debris.spawned > 0
	print("SMOKE state=%s ticks=%d tile_broken=%d chunk_warn=%d chunk_fall=%d chunk_land=%d crush=%d hurt=%d debris=%d sfx=%d tiles_mismatch=%d"
		% [world.state(), world.tick, c.call("tile_broken"), c.call("chunk_warn"), c.call("chunk_fall"), c.call("chunk_land"),
		c.call("crush"), c.call("hurt"), debris.spawned, sfx.played, bad])
	if ok:
		print("SMOKE_OK")
	get_tree().quit(0 if ok else 1)
