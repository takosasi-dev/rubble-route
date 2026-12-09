# 画面の決まり(共通 §4): 揺れ 0 ならカメラが動かない・白い光を切ったら重ねない。fx だけと、本物の面の画面(ui/play.gd)に記録を流しての両方で確かめる。
# 普段の値では揺れも光も出ることも確かめる(確かめが空振りしていないこと)。音は鳴らさない(窓なしは音の出口が無い)。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const Fx := preload("res://ui/fx.gd")
const World := preload("res://core/world.gd")
const Play := preload("res://ui/play.gd")
const Main := preload("res://ui/main.gd")
const INFO := {"id": "1-1", "path": B.SMOKE_STAGE, "boss": false}


func _new_play() -> Play:
	Main.register_inputs()
	var play := Play.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(play)
	play.start(INFO)
	return play


func test_fx_shake_zero_and_flash_off() -> bool:
	var land := {"type": "chunk_land", "id": 1, "size": 40}
	var dmg := {"type": "tile_changed", "x": 3, "y": 4, "mat": 2, "damage": 1}
	var hit := {"type": "enemy_hit", "enemy": 7, "hp": 1}
	var rects := {7: Rect2(0, 0, 32, 36)}
	var on := Fx.new()
	var off := Fx.new()
	off.shake_scale = 0.0
	off.flash_on = false
	for fx: Fx in [on, off]:
		for e: Dictionary in [land, dmg, hit]:
			fx.on_event(e, 1000, rects)
	var moved := false
	for t in range(1000, 1000 + B.SHAKE_MS, 7):
		eq(off.shake_offset(t), Vector2.ZERO, "揺れ 0 なら動かない(%d ms)" % t)
		moved = moved or on.shake_offset(t) != Vector2.ZERO
	ok(moved, "普段の値では揺れる")
	ok(on.shake_offset(1000 + 5).length() <= B.SHAKE_MAX + 0.01, "揺れには上限がある(FR-11)")
	eq(off.flashes.size(), 0, "光を切ったら重ねない")
	eq(on.flashes.size(), 2, "普段はマスと敵に光")
	return true


## 本物の画面に記録を流す。各 10 tick ごとにカメラの揺れと光の数を集める。
func _run_main(shake: float, flash: bool) -> Dictionary:
	var main := _new_play()
	main.fx.shake_scale = shake
	main.fx.flash_on = flash
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(B.SMOKE_REPLAY))
	var offsets := 0
	var flashes := 0
	var i := 0
	for inp: Dictionary in World.decode_inputs(doc["inputs"]):
		main._step(inp)
		i += 1
		if i % 10 == 0 or main.fx.flashes.size() > 0:
			main._draw_snapshot()
			if main.camera.offset != Vector2.ZERO:
				offsets += 1
			flashes += main.fx.flashes.size()
	var out := {"offsets": offsets, "flashes": flashes, "state": main.world.state(), "debris": main.debris.spawned}
	main.free()
	return out


func test_main_scene_shake_zero_and_flash_off() -> bool:
	var normal := _run_main(1.0, true)
	var quiet := _run_main(0.0, false)
	eq(normal["state"], "clear", "画面を通しても記録で出口に着く")
	ok(normal["offsets"] > 0, "普段の値ではカメラが揺れる")
	ok(normal["flashes"] > 0, "普段の値では光る")
	ok(normal["debris"] > 0, "破片が出る")
	eq(quiet["offsets"], 0, "揺れ 0 でカメラが動かない")
	eq(quiet["flashes"], 0, "光を切ったら重ねない")
	return true


func test_multi_crush_shows_note() -> bool:
	# まとめ(D-9)は点を変えず、文字を出すだけ(2026-12-09 の決定)
	var play := _new_play()
	play.world._events.append({"type": "multi_crush", "count": 3})
	play._step({"x": 0, "up": false, "down": false, "jump": false, "smash": false})
	play._draw_snapshot()
	eq(play.message.text, S.MULTI_CRUSH % 3, "まとめの文字が出る")
	play._multi_until = 0
	play._draw_snapshot()
	eq(play.message.text, "", "時間が過ぎると消える")
	play.free()
	return true


func test_real_time_input_and_restart() -> bool:
	# 依頼者が遊ぶ道(_process の時計・InputMap・restart の長押し)を、Input.action_press で通す
	var main := _new_play()
	var x0: float = main.world.player.pos.x
	Input.action_press("move_right")
	for i in 60:
		main._process(1.0 / 60.0)
	Input.action_release("move_right")
	ok(main.world.player.pos.x > x0 + 100.0, "move_right で右へ歩く: %.1f → %.1f" % [x0, main.world.player.pos.x])
	var ticks: int = main.world.tick
	ok(ticks >= 100 and ticks <= 8 * 60, "経った時間ぶん step(1 秒で約 120、1 フレームの上限 %d): %d" % [B.MAX_STEPS_PER_FRAME, ticks])
	Input.action_press("restart")
	for i in int(ceil(float(B.RESTART_HOLD_TICKS) / B.TICK_HZ / 0.05)) + 2:
		main._process(0.05)
	Input.action_release("restart")
	ok(int(main.counts.get("respawn", 0)) >= 1, "restart の長押しで戻る(core の respawn)")
	eq(main.world.player.pos.x, x0, "チェックポイントを通る前なので、スタートの位置に戻る")
	main.free()
	return true
