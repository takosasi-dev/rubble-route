# 敵の種類(仕様書 §9.9)。Phase 1 は walker だけ: 歩き、壁と崖の手前で向きを変える。叩いて 2 回で倒れる。落ちてきた塊で倒れる(D-8)。
# 位置 pos は足元の真ん中(px)。当たりは balance の WALKER_W × WALKER_H の箱(絵からは作らない)。
extends RefCounted

const B := preload("res://core/balance.gd")


class Enemy:
	extends RefCounted
	var id := 0
	var kind := "walker"
	var pos := Vector2.ZERO
	var vy := 0.0
	var facing := -1
	var hp := B.WALKER_HP
	var grounded := false

	func rect_at(p: Vector2) -> Rect2:
		return Rect2(p.x - B.WALKER_W / 2.0, p.y - B.WALKER_H, B.WALKER_W, B.WALKER_H)

	func rect() -> Rect2:
		return rect_at(pos)

	func update(world: RefCounted) -> void:
		vy = minf(vy + B.GRAVITY * B.DT, B.MAX_FALL)
		var want := pos + Vector2(0, vy * B.DT)
		if world.collides(rect_at(want)):
			if vy > 0.0:
				grounded = true
			vy = 0.0
		else:
			pos = want
			grounded = false
		if not grounded:
			return
		var t := float(B.TILE_PX)
		var ahead := pos + Vector2(facing * B.WALKER_SPEED * B.DT, 0)
		var foot := Vector2(pos.x + facing * (B.WALKER_W / 2.0 + 1.0), pos.y + 1.0)
		var ledge: bool = not world.solid_cell(int(floorf(foot.x / t)), int(floorf(foot.y / t)))
		if ledge or world.collides(rect_at(ahead)):
			facing = -facing
		else:
			pos = ahead


static func make(id: int, kind: String, cell: Vector2i) -> Enemy:
	var e := Enemy.new()
	e.id = id
	e.kind = kind
	e.pos = Vector2((cell.x + 0.5) * B.TILE_PX, (cell.y + 1) * B.TILE_PX)
	return e
