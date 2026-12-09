# 面の上の物の絵(形だけ。_draw の図形。絵の作り込みは Phase 5): 出口・チェックポイントの旗・埋まった宝石のかすかな光(D-11)・出ている宝石・
# 樽(点いたら赤く)・弾・敵 6 種とボス(予兆の間は赤い輪と「!」)・ボスが居る間の出口の格子・溜めの輪・白い光(fx)。core の snapshot と、stage_view が写した宝石のマスを描くだけ。
extends Node2D

const B := preload("res://core/balance.gd")
const Kit := preload("res://ui/kit.gd")

var fx: RefCounted
var stage_view: TileMapLayer  # 埋まった宝石のマス(stage_view.gems)を読む
var exit_cell := Vector2i.ZERO
var _snap: Dictionary = {}


func show_snapshot(snap: Dictionary) -> void:
	_snap = snap
	queue_redraw()


func _draw() -> void:
	var t := float(B.TILE_PX)
	var line := Kit.color("line")
	var door := Rect2((exit_cell.x - 0.5) * t, (exit_cell.y - 1) * t, 2 * t, 2 * t)
	draw_rect(door, Kit.color("exit"))
	draw_rect(door.grow(-6.0), Kit.color("bedrock"))
	if not _snap.is_empty() and not _snap["exit_open"]:  # ボスが居る間は閉じている(格子)
		for k in range(1, 4):
			var x := door.position.x + door.size.x * k / 4.0
			draw_line(Vector2(x, door.position.y + 4.0), Vector2(x, door.end.y - 4.0), Kit.color("metal"), 4.0)
	draw_rect(door, line, false, 3.0)
	if _snap.is_empty():
		return
	var tick: int = _snap["tick"]
	for i in _snap["checkpoints"].size():
		var c: Vector2i = _snap["checkpoints"][i]
		var base := Vector2((c.x + 0.3) * t, (c.y + 1) * t)
		draw_line(base, base - Vector2(0, t * 1.4), line, 3.0)
		var flag := Kit.color("checkpoint") if i <= int(_snap["checkpoint"]) else Kit.color("stone")
		draw_colored_polygon(PackedVector2Array([base - Vector2(0, t * 1.4), base - Vector2(-t * 0.6, t * 1.2), base - Vector2(0, t * 1.0)]), flag)
	if stage_view != null:
		var glow := Color(Kit.color("gem"), 0.25 + 0.15 * sin(tick * 0.05))  # 埋まった宝石は、ほんの少し光る(D-11)
		for c: Vector2i in stage_view.gems:
			draw_circle((Vector2(c) + Vector2(0.5, 0.5)) * t, t * 0.22, glow)
	for g: Dictionary in _snap["gems"]:
		_gem(g["pos"], line)
	for b: Dictionary in _snap["barrels"]:
		var p: Vector2 = b["pos"]
		var r := Rect2(p.x - B.BARREL_W / 2.0, p.y - B.BARREL_H, B.BARREL_W, B.BARREL_H)
		draw_rect(r, Kit.color("tell") if int(b["fuse"]) > 0 else Kit.color("barrel"))
		draw_line(r.position + Vector2(0, r.size.y * 0.3), r.position + Vector2(r.size.x, r.size.y * 0.3), line, 2.0)
		draw_line(r.position + Vector2(0, r.size.y * 0.7), r.position + Vector2(r.size.x, r.size.y * 0.7), line, 2.0)
		draw_rect(r, line, false, 2.0)
	for s: Vector2 in _snap["shots"]:
		draw_circle(s, B.SHOT_R + 1.0, Kit.color("shot"))
		draw_arc(s, B.SHOT_R + 1.0, 0.0, TAU, 12, line, 1.5)
	for e: Dictionary in _snap["enemies"]:
		_enemy(e, line, tick)
	var pl: Dictionary = _snap["player"]
	if int(pl["charge"]) > 0:
		var full := int(pl["charge"]) > B.CHARGE_TICKS
		var k := clampf(float(pl["charge"]) / B.CHARGE_TICKS, 0.0, 1.0)
		var c: Vector2 = pl["pos"] - Vector2(0, B.PLAYER_H / 2.0)
		draw_arc(c, 46.0, -PI / 2, -PI / 2 + TAU * k, 40, Color.WHITE if full else Color(Kit.color("helmet"), 0.8), 5.0 if full else 3.0)
	if fx != null:
		fx.draw_flashes(self)


## 箱に内接する楕円の点(塗り用)。
static func _oval(r: Rect2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in 20:
		var a := TAU * k / 20.0
		pts.append(r.get_center() + Vector2(cos(a) * r.size.x / 2.0, sin(a) * r.size.y / 2.0))
	return pts


func _gem(p: Vector2, line: Color) -> void:
	var s := B.GEM_BOX * 0.45
	var pts := PackedVector2Array([p + Vector2(0, -s), p + Vector2(s * 0.8, 0), p + Vector2(0, s), p + Vector2(-s * 0.8, 0)])
	draw_colored_polygon(pts, Kit.color("gem"))
	pts.append(pts[0])
	draw_polyline(pts, line, 2.0)


func _enemy(e: Dictionary, line: Color, tick: int) -> void:
	var kind: String = e["kind"]
	var size: Vector2 = B.ENEMY_SIZE[kind]
	var p: Vector2 = e["pos"]
	var f := float(e["facing"])
	var body := Rect2(p.x - size.x / 2.0, p.y - size.y, size.x, size.y)
	var col := Kit.color(kind)
	if bool(e.get("under", false)):  # 地中の boss_3: 盛り上がった土だけ。予兆の間は揺れて赤い輪
		var shake := sin(tick * 0.9) * 4.0 if int(e["tell"]) > 0 else 0.0
		var base := Vector2(p.x + shake, p.y)
		draw_colored_polygon(PackedVector2Array([base + Vector2(-size.x * 0.4, 0), base + Vector2(0, -16), base + Vector2(size.x * 0.4, 0)]), Kit.color("dirt"))
		if int(e["tell"]) > 0:
			draw_arc(base - Vector2(0, size.y / 2.0), size.x * 0.6, 0.0, TAU, 24, Kit.color("tell"), 3.0)
		return
	match kind:
		"boss_2":  # 大きな蛙(形だけ)。かがむ間は低く、跳んでいる間は縦に伸びる。休む間は喉が膨らむ
			var squash := 0.75 if int(e["tell"]) > 0 else (1.15 if bool(e["charging"]) else 1.0)
			var h := size.y * squash
			var b := Rect2(p.x - size.x / 2.0, p.y - h, size.x, h)
			var pts := PackedVector2Array()
			for k in 17:
				var a := PI + PI * k / 16.0
				pts.append(Vector2(b.get_center().x + cos(a) * b.size.x * 0.5, b.end.y + sin(a) * b.size.y))
			draw_colored_polygon(pts, col)
			draw_polyline(pts, line, 2.0)
			for s: float in [-1.0, 1.0]:
				draw_circle(Vector2(b.get_center().x + s * b.size.x * 0.22, b.position.y + 6.0), 9.0, Kit.color("boss_belly"))
			if int(e["stun"]) > 0:
				draw_circle(Vector2(b.get_center().x + f * b.size.x * 0.25, b.end.y - b.size.y * 0.3), 8.0 + sin(tick * 0.2) * 3.0, Kit.color("boss_belly"))
		"boss_3":  # 大きな土竜(形だけ)。丸い体と前の爪
			draw_colored_polygon(_oval(body), col)
			var claw := Vector2(p.x + f * size.x * 0.5, p.y - 10.0)
			for k in 3:
				draw_line(claw + Vector2(0, -k * 7.0), claw + Vector2(f * 14.0, -k * 7.0 - 4.0), Kit.color("boss_belly"), 4.0)
			draw_circle(Vector2(p.x + f * size.x * 0.45, p.y - size.y * 0.55), 6.0, Kit.color("boss_belly"))  # 鼻
		"boss_4":  # 鉄の掘削機(形だけ)。箱の体・前の錐・下の履帯
			draw_rect(Rect2(body.position + Vector2(0, size.y * 0.2), Vector2(size.x, size.y * 0.6)), col)
			draw_rect(Rect2(body.position.x, body.end.y - size.y * 0.25, size.x, size.y * 0.25), Kit.color("line"))
			var tip := Vector2(p.x + f * size.x * 0.5, p.y - size.y * 0.5)
			var spin := 4.0 if (tick / 4) % 2 == 0 else -4.0
			draw_colored_polygon(PackedVector2Array([tip + Vector2(0, -18), tip + Vector2(f * 30, spin), tip + Vector2(0, 18)]), Kit.color("metal"))
		"bat":
			var flap := 6.0 if (tick / 8) % 2 == 0 else -4.0
			var c := body.get_center()
			draw_colored_polygon(PackedVector2Array([c, c + Vector2(-size.x * 0.9, -flap), c + Vector2(-size.x * 0.3, 4)]), col)
			draw_colored_polygon(PackedVector2Array([c, c + Vector2(size.x * 0.9, -flap), c + Vector2(size.x * 0.3, 4)]), col)
			draw_circle(c, size.y * 0.45, col)
		"turret":
			draw_rect(body, col)
			var mouth := body.get_center() + Vector2(f * size.x * 0.5, 0)
			draw_rect(Rect2(mouth - Vector2(0 if f > 0 else 10, 5), Vector2(10, 10)), line)
			if e["attached"]:
				draw_line(body.get_center() - Vector2(f * size.x * 0.5, 0), body.get_center() - Vector2(f * size.x * 0.5 + f * 6.0, 0), line, 4.0)
		"armored":
			draw_rect(body, col)
			draw_rect(Rect2(body.position + Vector2(3, 3), Vector2(size.x - 6, size.y * 0.35)), Kit.color("metal"))
		"bomber":
			draw_rect(body, col)
			if int(e["tell"]) > 0:  # 振りかぶっている樽
				var hold := Rect2(p.x - f * 8.0 - B.BARREL_W * 0.35, p.y - size.y - B.BARREL_H * 0.6, B.BARREL_W * 0.7, B.BARREL_H * 0.6)
				draw_rect(hold, Kit.color("barrel"))
		"boss_1":  # 背に殻を負った、地を這う大きな獣(形だけ。絵は Phase 5)。ふらつく間は揺れる
			var wob := Vector2(sin(tick * 0.6) * 3.0, 0) if int(e["stun"]) > 0 else Vector2.ZERO
			var b := Rect2(body.position + wob, body.size)
			draw_rect(Rect2(b.position + Vector2(0, b.size.y * 0.35), Vector2(b.size.x, b.size.y * 0.65)), col)
			var shell := PackedVector2Array()
			for k in 13:
				var a := PI + PI * k / 12.0
				shell.append(b.get_center() + Vector2(cos(a) * b.size.x * 0.48, sin(a) * b.size.y * 0.62 + b.size.y * 0.12))
			draw_colored_polygon(shell, Kit.color("boss_shell"))
			draw_polyline(shell, line, 2.0)
			var jaw := Vector2(b.get_center().x + f * b.size.x * 0.5, b.end.y - b.size.y * 0.3)
			draw_colored_polygon(PackedVector2Array([jaw + Vector2(0, -12), jaw + Vector2(f * 16, 0), jaw + Vector2(0, 10)]), Kit.color("metal"))
			if bool(e["charging"]):
				for k in 3:
					var y := b.position.y + b.size.y * (0.4 + 0.2 * k)
					draw_line(Vector2(b.get_center().x - f * b.size.x * 0.6, y), Vector2(b.get_center().x - f * b.size.x * 0.95, y), line, 2.0)
		"digger":
			draw_rect(body, col)
			var tip := body.get_center() + Vector2(f * size.x * 0.5, 0)
			draw_colored_polygon(PackedVector2Array([tip + Vector2(0, -8), tip + Vector2(f * 12, 0), tip + Vector2(0, 8)]), Kit.color("metal"))
		_:
			draw_rect(body, col)
	if kind != "bat" and kind != "boss_2" and kind != "boss_3":
		draw_rect(body, line, false, 2.0)
	var eye := Vector2(p.x + f * size.x * 0.22, p.y - size.y * 0.65)
	draw_circle(eye, 4.0, Color.WHITE)
	draw_circle(eye + Vector2(f * 1.5, 0), 2.0, line)
	if int(e["tell"]) > 0:  # 予兆: 赤い輪と「!」
		var c := body.get_center()
		draw_arc(c, maxf(size.x, size.y) * 0.8, 0.0, TAU, 24, Kit.color("tell"), 3.0)
		var top := Vector2(c.x, body.position.y - 22.0)
		draw_line(top, top + Vector2(0, 10), Kit.color("tell"), 4.0)
		draw_circle(top + Vector2(0, 15), 2.5, Kit.color("tell"))
