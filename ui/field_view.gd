# 面の上の物の絵: 出口(枠)・敵(walker は形だけ、_draw の図形)・溜めの輪・白い光(fx)。core の snapshot を描くだけ。
# 敵と出口の絵は Phase 2 以降(FR-22)。ここでは位置と向きが分かる形にする。
extends Node2D

const B := preload("res://core/balance.gd")
const Kit := preload("res://ui/kit.gd")

var fx: RefCounted
var exit_cell := Vector2i.ZERO
var _enemies: Array = []
var _player: Dictionary = {}


func show_snapshot(snap: Dictionary) -> void:
	_enemies = snap["enemies"]
	_player = snap["player"]
	queue_redraw()


func _draw() -> void:
	var t := float(B.TILE_PX)
	var line := Kit.color("line")
	var door := Rect2((exit_cell.x - 0.5) * t, (exit_cell.y - 1) * t, 2 * t, 2 * t)
	draw_rect(door, Kit.color("exit"))
	draw_rect(door.grow(-6.0), Kit.color("bedrock"))
	draw_rect(door, line, false, 3.0)
	for e: Dictionary in _enemies:
		var p: Vector2 = e["pos"]
		var body := Rect2(p.x - B.WALKER_W / 2.0, p.y - B.WALKER_H, B.WALKER_W, B.WALKER_H)
		draw_rect(body, Kit.color("walker"))
		draw_rect(body, line, false, 2.0)
		var eye := Vector2(p.x + e["facing"] * B.WALKER_W * 0.22, p.y - B.WALKER_H * 0.65)
		draw_circle(eye, 4.0, Color.WHITE)
		draw_circle(eye + Vector2(e["facing"] * 1.5, 0), 2.0, line)
	if not _player.is_empty() and int(_player["charge"]) > 0:
		var full := int(_player["charge"]) > B.CHARGE_TICKS
		var k := clampf(float(_player["charge"]) / B.CHARGE_TICKS, 0.0, 1.0)
		var c: Vector2 = _player["pos"] - Vector2(0, B.PLAYER_H / 2.0)
		draw_arc(c, 46.0, -PI / 2, -PI / 2 + TAU * k, 40, Color.WHITE if full else Color(Kit.color("helmet"), 0.8), 5.0 if full else 3.0)
	if fx != null:
		fx.draw_flashes(self)
