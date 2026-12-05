# 揺れている塊・落ちている塊の絵(仮の色のマス)。core の snapshot の chunks を描くだけ。
# 揺れている間は横に震わせ、ひびの線を足す(D-4 の予告)。この震えは遊びの合図なので、画面の揺れの設定では消さない。
extends Node2D

const B := preload("res://core/balance.gd")
const Kit := preload("res://ui/kit.gd")
const MATS := ["", "dirt", "brick", "stone", "glass", "metal", "bedrock"]

var _chunks: Array = []
var _tick := 0


func show_chunks(chunks: Array, tick: int) -> void:
	_chunks = chunks
	_tick = tick
	queue_redraw()


func _draw() -> void:
	var t := float(B.TILE_PX)
	var line := Kit.color("line")
	for c: Dictionary in _chunks:
		var warn: bool = c["state"] == "warn"
		var dx := (B.WARN_JITTER_PX if (_tick / 3 + int(c["id"])) % 2 == 0 else -B.WARN_JITTER_PX) if warn else 0.0
		for cell: Array in c["cells"]:
			var r := Rect2(cell[0] * t + dx, cell[1] * t + float(c["offset_y"]), t, t)
			var col := Kit.color(MATS[int(cell[2])])
			draw_rect(r, col.darkened(0.35))
			draw_rect(r.grow(-2.0), col.darkened(0.3 * mini(int(cell[3]), 1)))
			if cell.size() > 4 and int(cell[4]) > 0:  # 宝石の入ったマス(塊と一緒に落ちる §10)
				draw_circle(r.get_center(), t * 0.22, Color(Kit.color("gem"), 0.35))
			if warn:
				draw_line(r.position + Vector2(t * 0.2, t * 0.15), r.get_center(), line, 2.0)
				draw_line(r.get_center(), r.position + Vector2(t * 0.75, t * 0.85), line, 2.0)
