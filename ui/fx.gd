# 手応えの演出の中身(共通 §4。仮): core の events を受けて、画面の揺れ(着地は塊の大きさで強く・上限あり FR-11)と白い光(叩いたマス・敵)を持つ。
# 揺れの強さ shake_scale が 0 なら揺れの値は必ず 0、flash_on が偽なら光を持たない(tests/test_ui.gd が確かめる)。時間は画面の時計(ms)。
# 判定はしない。ヒットストップは core が持つ。
extends RefCounted

const B := preload("res://core/balance.gd")

var shake_scale := B.SHAKE_SCALE
var flash_on := B.FLASH_ON
var flashes: Array = []  # {rect: Rect2, at: ms}
var _amp := 0.0
var _at := -100000


## e を受ける。enemy_rects は敵の id → 今の箱(白い光を重ねる所)。
func on_event(e: Dictionary, now: int, enemy_rects: Dictionary) -> void:
	var t := float(B.TILE_PX)
	match e["type"]:
		"chunk_land":
			_shake(minf(e["size"] * B.SHAKE_PER_CELL, B.SHAKE_MAX), now)
		"smash":
			if e["charged"] and e["hit"]:
				_shake(B.SHAKE_CHARGED, now)
		"explode":
			_shake(B.SHAKE_EXPLODE, now)
		"tile_changed":
			if int(e["damage"]) > 0:
				_flash(Rect2(e["x"] * t, e["y"] * t, t, t), now)
		"enemy_hit":
			if enemy_rects.has(e["enemy"]):
				_flash(enemy_rects[e["enemy"]], now)


func _shake(amount: float, now: int) -> void:
	if shake_scale <= 0.0:
		return
	_amp = maxf(_amp * _left(now), amount * shake_scale)
	_at = now


func _flash(r: Rect2, now: int) -> void:
	if flash_on:
		flashes.append({"rect": r, "at": now})


func _left(now: int) -> float:
	return clampf(1.0 - float(now - _at) / B.SHAKE_MS, 0.0, 1.0)


## カメラに足す揺れ。shake_scale 0 なら必ず 0。
func shake_offset(now: int) -> Vector2:
	if shake_scale <= 0.0:
		return Vector2.ZERO
	var a := _amp * _left(now)
	if a <= 0.0:
		return Vector2.ZERO
	return Vector2(sin(now * 0.91), cos(now * 1.37)) * a


func update(now: int) -> void:
	flashes = flashes.filter(func(f: Dictionary) -> bool: return now - int(f["at"]) < B.FLASH_MS)


func draw_flashes(ci: CanvasItem) -> void:
	for f: Dictionary in flashes:
		ci.draw_rect(f["rect"], Color(1, 1, 1, 0.85))
