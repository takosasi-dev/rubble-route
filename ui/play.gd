# 面を遊ぶ画面(仕様書 §2 の「面」)。経った時間ぶん world.step() を回し、events と snapshot を描くだけ。当たり・体力・状態は core が決める。
# マス目は最初とやり直し(respawn)で grid_dump()、その後は tile_changed で TileMapLayer に写す(INV-2)。揺れ・白い光・破片・音は events を見て出す。
# 出口に着いたら CLEAR_WAIT_MS 待って cleared を出す。feed に入力の列があれば(--smoke・テスト)時計を待たずにそれを流す。
extends Node2D

signal cleared(info: Dictionary)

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
const SHEET_ANIMS := {"run": "run", "smash": "smash"}  # これ以外の動き(跳ぶ・溜め・当たった)はまだ待機の絵
# events → 鳴らす音(smash・tile_changed・chunk_land は下で別に決める)
const SOUNDS := {"enemy_hit": "hit", "tile_broken": "break", "chunk_warn": "warn", "crush": "crush", "hurt": "hurt", "explode": "explode",
	"shot": "shot", "throw": "throw", "enemy_warn": "tell", "gem": "gem", "checkpoint": "checkpoint", "enemy_block": "clank",
	"boss_hit": "crush", "boss_bump": "land", "boss_leap": "throw", "boss_dive": "break", "boss_emerge": "explode"}

var world: World
var stage_info: Dictionary = {}  # areas() の面 {id, path, boss}
var stage_view: StageView
var chunk_view: ChunkView
var field_view: FieldView
var debris: Debris
var actor: Actor
var camera: Camera2D
var hud: Label
var message: Label
var fx := Fx.new()
var sfx: Node  # main の効果音(audio/sfx.gd)。無ければ鳴らさない
var running := true  # 一時停止の間は偽(main が決める)
var feed: Array = []  # 流す入力の列(空なら Input を読む)
var feed_rate := B.SMOKE_STEPS_PER_FRAME  # 1 フレームに流す tick の数
var counts := {}  # events の種類 → 数(smoke が見る)
var kinds_down := {}  # 倒した敵の種類 → 数(smoke が見る)
var _feed_i := 0
var _acc := 0.0
var _enemy_rects := {}
var _charge_full := false
var _note_until := 0  # チェックポイントの文字を出しておく時刻(ms)
var _multi_until := 0  # まとめ(D-9)の文字を出しておく時刻(ms)
var _multi_count := 0
var _clear_at := -1  # 出口に着いた時刻(ms)
var _sent := false


func _ready() -> void:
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
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = _label(layer, Vector2(24, 16), 26, HORIZONTAL_ALIGNMENT_LEFT)
	message = _label(layer, Vector2(0, 260), 44, HORIZONTAL_ALIGNMENT_CENTER)
	var sheet := Sprites.load_sheet("player")
	if sheet.is_empty():
		message.text = S.SHEET_MISSING
	else:
		actor.setup(sheet, "idle", 1)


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


## 面を最初から始める。読めなければ理由を返す(§10: 読み込まない)。
func start(info: Dictionary) -> String:
	stage_info = info
	var r := StageStore.load_stage(info["path"])
	if not r["ok"]:
		world = null
		return r["error"]
	world = World.new(r["stage"], 1)
	stage_view.load_dump(world.grid_dump())
	field_view.exit_cell = world.exit_cell
	message.text = ""
	_acc = 0.0
	_feed_i = 0
	_clear_at = -1
	_sent = false
	_draw_snapshot()
	return ""


func _input_now() -> Dictionary:
	return {
		"x": int(Input.is_action_pressed("move_right")) - int(Input.is_action_pressed("move_left")),
		"up": Input.is_action_pressed("aim_up"), "down": Input.is_action_pressed("aim_down"),
		"jump": Input.is_action_pressed("jump"), "smash": Input.is_action_pressed("smash"), "restart": Input.is_action_pressed("restart"),
	}


func _process(delta: float) -> void:
	if world == null or not running:
		return
	if not feed.is_empty():
		for i in feed_rate:
			if _feed_i >= feed.size() or world.state() == "clear":
				break
			_step(feed[_feed_i])
			_feed_i += 1
	else:
		_acc += delta
		var n := mini(int(_acc * B.TICK_HZ), B.MAX_STEPS_PER_FRAME)
		_acc = minf(_acc - float(n) / B.TICK_HZ, 1.0 / B.TICK_HZ)  # 遅れた分は捨てる(1 フレームの上限)
		var inp := _input_now()
		for i in n:
			_step(inp)
	_draw_snapshot()
	var now := Time.get_ticks_msec()
	if world.state() == "clear" and not _sent:
		if _clear_at < 0:
			_clear_at = now
		if now - _clear_at >= (0 if not feed.is_empty() else B.CLEAR_WAIT_MS):
			_sent = true
			cleared.emit(world.clear_info.duplicate())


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
		elif type == "multi_crush":  # 崩れ 1 回で 2 体以上(D-9)。点は作らず表示だけ(2026-12-09 の決定)
			_multi_until = now + B.MULTI_NOTE_MS
			_multi_count = int(e["count"])
		stage_view.apply(e)
		fx.on_event(e, now, _enemy_rects)
		_sound_and_debris(e)
		if type == "smash" and actor.sprite_frames != null:
			actor.show_anim("smash", world.player.facing, true)


func _play(sound: String, db: float = 0.0) -> void:
	if sfx != null:
		sfx.play(sound, db)


func _sound_and_debris(e: Dictionary) -> void:
	match e["type"]:
		"smash":
			if not e["hit"]:
				_play("clank")
		"tile_changed":
			if int(e["damage"]) > 0:
				_play("hit")
		"chunk_land":
			_play("land", minf(e["size"] * B.LAND_DB_PER_CELL, B.LAND_DB_MAX) - B.LAND_DB_MAX)
		var type:
			if SOUNDS.has(type):
				_play(SOUNDS[type])
	if e["type"] == "tile_broken":
		debris.burst(Vector2(e["x"], e["y"]), int(e["mat"]))


func _draw_snapshot() -> void:
	var snap := world.snapshot()
	var p: Dictionary = snap["player"]
	_enemy_rects.clear()
	var boss_hp := -1
	var boss_max := 0
	for e: Dictionary in snap["enemies"]:
		var ep: Vector2 = e["pos"]
		var sz: Vector2 = B.ENEMY_SIZE[e["kind"]]
		_enemy_rects[e["id"]] = Rect2(ep.x - sz.x / 2.0, ep.y - sz.y, sz.x, sz.y)
		if B.BOSS_HP.has(e["kind"]):
			boss_hp = e["hp"]
			boss_max = B.BOSS_HP[e["kind"]]
	var full := int(p["charge"]) > B.CHARGE_TICKS
	if full and not _charge_full:
		_play("charge")
	_charge_full = full
	chunk_view.show_chunks(snap["chunks"], snap["tick"])
	field_view.show_snapshot(snap)
	if actor.sprite_frames != null:
		actor.position = p["pos"]
		if p["anim"] != "smash" or actor.animation != "smash":
			actor.show_anim(SHEET_ANIMS.get(p["anim"], "idle"), p["facing"])
		actor.modulate.a = 0.4 if int(p["invuln"]) > 0 and (int(snap["tick"]) / 6) % 2 == 0 else 1.0
	var total: int = snap["gems_total"]
	hud.text = S.HUD_STAGE % [stage_info.get("id", ""), p["hp"], B.PLAYER_HP, total - int(snap["gems_left"]), total, snap["tick"] * B.DT]
	if boss_hp >= 0:
		hud.text += "\n" + S.HUD_BOSS % [boss_hp, boss_max]
	var now := Time.get_ticks_msec()
	if world.state() == "down":
		message.text = S.DOWN
	elif world.state() == "clear":
		message.text = S.CLEARED
	else:
		message.text = S.MULTI_CRUSH % _multi_count if now < _multi_until else (S.CHECKPOINT if now < _note_until else "")
	fx.update(now)
	var view := get_viewport_rect().size
	var t := float(B.TILE_PX)
	var pos: Vector2 = p["pos"]
	camera.position = Vector2(clampf(pos.x, view.x / 2.0, maxf(view.x / 2.0, world.grid.w * t - view.x / 2.0)),
		clampf(pos.y - t, view.y / 2.0, maxf(view.y / 2.0, world.grid.h * t - view.y / 2.0)))
	camera.offset = fx.shake_offset(now)
