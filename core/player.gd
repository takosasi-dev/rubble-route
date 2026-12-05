# 自分: 走る・跳ぶ(押す長さで高さが変わる)・1 マスの段を登る・叩く(前・上・下)・溜め叩き(仕様書 FR-1〜3)。
# 位置 pos は足元の真ん中(px)。当たりは balance の PLAYER_W × PLAYER_H の箱。ぶつかる相手は world.collides() が答える。
# 叩くのは離した時。前を叩く時は、体の上の行から下の行へ見て、最初に詰まっているマスを叩く(仕様書に無い決め。報告に書いた)。
extends RefCounted

const B := preload("res://core/balance.gd")

var pos := Vector2.ZERO
var vel := Vector2.ZERO
var facing := 1
var hp := B.PLAYER_HP
var grounded := false
var charge := 0  # 叩くを押している tick
var smash_cd := 0
var pending_dir := ""  # 叩いてすぐ(smash_cd の間)に離した叩くは貯めておき、明けたら叩く(連打で抜けない)
var pending_charged := false
var smash_anim := 0
var invuln := 0
var down := false


func rect_at(p: Vector2) -> Rect2:
	return Rect2(p.x - B.PLAYER_W / 2.0, p.y - B.PLAYER_H, B.PLAYER_W, B.PLAYER_H)


func rect() -> Rect2:
	return rect_at(pos)


## 1 tick。inp: {x, up, down, jump_held, jump_pressed, smash_held, smash_released}。叩いたら叩く中身を返す(無ければ空)。
func update(world: RefCounted, inp: Dictionary) -> Dictionary:
	var t := float(B.TILE_PX)
	smash_cd = maxi(smash_cd - 1, 0)
	smash_anim = maxi(smash_anim - 1, 0)
	invuln = maxi(invuln - 1, 0)
	var ix: int = 0 if down else int(inp["x"])
	if ix != 0:
		facing = ix
	var accel := B.GROUND_ACCEL if grounded else B.AIR_ACCEL
	vel.x = move_toward(vel.x, ix * B.RUN_SPEED, accel * B.DT)
	if not down and grounded and inp["jump_pressed"]:
		vel.y = -B.JUMP_SPEED
		grounded = false
	if vel.y < -B.JUMP_RELEASE_SPEED and not inp["jump_held"]:
		vel.y = -B.JUMP_RELEASE_SPEED
	vel.y = minf(vel.y + B.GRAVITY * B.DT, B.MAX_FALL)
	_move_x(world, vel.x * B.DT, t)
	_move_y(world, vel.y * B.DT)
	if down:
		charge = 0
		return {}
	var out := {}
	if inp["smash_released"]:
		pending_dir = "up" if inp["up"] else ("down" if inp["down"] else "front")
		pending_charged = charge > B.CHARGE_TICKS
	if pending_dir != "" and smash_cd == 0:
		out = targets(world, pending_dir, pending_charged)
		pending_dir = ""
		smash_cd = B.SMASH_COOLDOWN_TICKS
		smash_anim = B.SMASH_ANIM_TICKS
	if inp["smash_held"] and smash_cd == 0:
		charge += 1
	else:
		charge = 0
	return out


## 叩く先: {dir, charged, cells: [Vector2i], rect: Rect2(敵に当てる範囲)}。
func targets(world: RefCounted, dir: String, charged: bool) -> Dictionary:
	var t := float(B.TILE_PX)
	var r := rect()
	var col := int(floorf(pos.x / t))
	var lower := int(floorf((r.end.y - 1.0) / t))
	var upper := int(floorf((r.position.y + 1.0) / t))
	var front := int(floorf((pos.x + facing * (B.PLAYER_W / 2.0 + t / 2.0)) / t))
	var cells: Array = []
	if charged:
		var x0: int
		var y0: int
		if dir == "front":
			x0 = front if facing > 0 else front - 2
			y0 = upper - 1
		elif dir == "up":
			x0 = col - 1
			y0 = upper - 3
		else:
			x0 = col - 1
			y0 = lower + 1
		for y in range(y0, y0 + 3):
			for x in range(x0, x0 + 3):
				cells.append(Vector2i(x, y))
		return {"dir": dir, "charged": true, "cells": cells, "rect": Rect2(x0 * t, y0 * t, 3 * t, 3 * t)}
	var hit_rect: Rect2
	if dir == "front":
		var pick := Vector2i(front, lower)
		for y in range(upper, lower + 1):
			if world.solid_cell(front, y):
				pick = Vector2i(front, y)
				break
		cells.append(pick)
		hit_rect = Rect2(front * t, upper * t, t, (lower - upper + 1) * t)
	else:
		var c := Vector2i(col, upper - 1 if dir == "up" else lower + 1)
		cells.append(c)
		hit_rect = Rect2(c.x * t, c.y * t, t, t)
	return {"dir": dir, "charged": false, "cells": cells, "rect": hit_rect}


func _move_x(world: RefCounted, dx: float, t: float) -> void:
	if dx == 0.0:
		return
	var want := pos + Vector2(dx, 0)
	if not world.collides(rect_at(want)):
		pos = want
		return
	# 1 マスの段を登る(FR-1): 足元の行の上まで持ち上げて通れれば登る
	if grounded:
		var top := floorf((pos.y - 1.0) / t) * t  # 足元の行の上の端(ちょうどの値にして、端数で段に引っ掛からないようにする)
		if pos.y - top > 0.0 and pos.y - top <= t:
			var up := Vector2(want.x, top)
			if not world.collides(rect_at(up)) and not world.collides(rect_at(Vector2(pos.x, top))):
				pos = up
				return
	pos.x = _slide(world, pos, Vector2(signf(dx), 0), absf(dx)).x
	vel.x = 0.0


func _move_y(world: RefCounted, dy: float) -> void:
	var want := pos + Vector2(0, dy)
	if not world.collides(rect_at(want)):
		pos = want
		grounded = false
		return
	pos = _slide(world, pos, Vector2(0, signf(dy)), absf(dy))
	var snap := roundf(pos.y / B.TILE_PX) * B.TILE_PX  # マスの端に乗ったなら、ちょうどの値にそろえる
	if absf(snap - pos.y) < 0.05 and not world.collides(rect_at(Vector2(pos.x, snap))):
		pos.y = snap
	if dy > 0.0:
		grounded = true
	vel.y = 0.0


## 二分で詰まる手前まで寄せる。1 tick の動きは 1 マスより小さい。
static func _slide(world: RefCounted, from: Vector2, dir: Vector2, dist: float) -> Vector2:
	var lo := 0.0
	var hi := dist
	for i in 12:
		var mid := (lo + hi) / 2.0
		if world.collides(Rect2(from + dir * mid - Vector2(B.PLAYER_W / 2.0, B.PLAYER_H), Vector2(B.PLAYER_W, B.PLAYER_H))):
			hi = mid
		else:
			lo = mid
	return from + dir * lo


func anim() -> String:
	if down:
		return "down"
	if invuln > B.HURT_INVULN_TICKS - 20:
		return "hurt"
	if smash_anim > 0:
		return "smash"
	if charge > 0:
		return "charge"
	if not grounded:
		return "jump" if vel.y < 0.0 else "fall"
	return "run" if absf(vel.x) > 10.0 else "idle"
