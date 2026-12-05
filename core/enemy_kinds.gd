# 敵 6 種(仕様書 §9.9): walker 歩く / digger 土を掘って近づく / bat 飛ぶ / turret 壁に付いて撃つ / armored 歩く(崩れでしか倒れない)/ bomber 樽を投げる。
# ボス boss_1(区域 1。案): 寄ってきて、予兆の後に突進し、壁か柱にぶつかると止まってふらつく。崩れでしか削れない(world)。
# 位置 pos は足元の真ん中(px)。当たりは balance の ENEMY_SIZE(絵からは作らない)。撃つ・投げる・突進は、必ず予兆(TELEGRAPH)を出してから。
# 倒す・当たる・潰すは world が決める。ここは動きと、world に頼む事(掘る・撃つ・投げる・ぶつかった)だけ。変数は値だけ(world._clone が写す)。
extends RefCounted

const B := preload("res://core/balance.gd")
const Grid := preload("res://core/grid.gd")
const KINDS := ["walker", "digger", "bat", "turret", "armored", "bomber", "boss_1"]


class Enemy:
	extends RefCounted
	var id := 0
	var kind := "walker"
	var pos := Vector2.ZERO
	var home := Vector2.ZERO  # bat が揺れる中心
	var vy := 0.0
	var facing := -1
	var hp := 0
	var grounded := false
	var static_ := false  # 面の json の "static": true。その場から動かない(1-1 の区間 3、仕様書 §1)
	var attached := false  # turret が壁に付いている
	var wall := Vector2i.ZERO  # turret の付いている壁のマス
	var tell := 0  # 予兆の残り(0 = 出していない)
	var cooldown := 0
	var dig := 0  # digger が前の土を掘っている長さ
	var charging := false  # boss_1 が突進している
	var stun := 0  # boss_1 がぶつかってふらついている残り

	func size() -> Vector2:
		return B.ENEMY_SIZE[kind]

	func rect_at(p: Vector2) -> Rect2:
		var s := size()
		return Rect2(p.x - s.x / 2.0, p.y - s.y, s.x, s.y)

	func rect() -> Rect2:
		return rect_at(pos)

	## 叩いても倒れない(turret は叩けない、armored とボスは崩れでしか倒れない)
	func smash_immune() -> bool:
		return not B.ENEMY_HP.has(kind)

	## 樽の爆発で倒れない(armored とボスは崩れでしか倒れない)
	func blast_immune() -> bool:
		return kind == "armored" or is_boss()

	func is_boss() -> bool:
		return kind.begins_with("boss_")

	## 1 tick。world に落ちて着地した(turret が壁を失って落ちた)時に true を返す。
	func update(world: RefCounted) -> bool:
		match kind:
			"bat":
				_fly(world)
				return false
			"turret":
				if attached:
					if not world.solid_cell(wall.x, wall.y):
						attached = false  # 付いている壁が壊れた・塊になって落ちた → 落ちる(§9.9)
						tell = 0
					else:
						_turret_fire(world)
						return false
				return _fall(world)
		_fall(world)
		if not grounded:
			return false
		match kind:
			"walker", "armored":
				if not static_:
					_patrol(world, B.WALKER_SPEED if kind == "walker" else B.ARMORED_SPEED)
			"digger":
				_dig(world)
			"bomber":
				_bomber(world)
			"boss_1":
				_boss_1(world)
		return false

	## 重さで落ちる。落ちていて着地した tick に true。
	func _fall(world: RefCounted) -> bool:
		var was := grounded
		vy = minf(vy + B.GRAVITY * B.DT, B.MAX_FALL)
		var want := pos + Vector2(0, vy * B.DT)
		if world.collides(rect_at(want)):
			if vy > 0.0:
				grounded = true
				var snap := Vector2(pos.x, floorf(want.y / B.TILE_PX) * B.TILE_PX)  # 床の上の端にそろえる(速く落ちた時に浮かない)
				if not world.collides(rect_at(snap)):
					pos = snap
			vy = 0.0
		else:
			pos = want
			grounded = false
		return grounded and not was

	## 歩き、壁と崖の手前で向きを変える。
	func _patrol(world: RefCounted, speed: float) -> void:
		var t := float(B.TILE_PX)
		var ahead := pos + Vector2(facing * speed * B.DT, 0)
		var foot := Vector2(pos.x + facing * (size().x / 2.0 + 1.0), pos.y + 1.0)
		var ledge: bool = not world.solid_cell(int(floorf(foot.x / t)), int(floorf(foot.y / t)))
		if ledge or world.collides(rect_at(ahead)):
			facing = -facing
		else:
			pos = ahead

	## 自分が近く(DIGGER_SENSE_*)に居れば、そちらへ歩く。前が土なら DIG_TICKS かけて掘る(world.dig。土以外は掘らずに待つ)。崖からは落ちる。
	func _dig(world: RefCounted) -> void:
		var t := float(B.TILE_PX)
		var pp: Vector2 = world.player.pos
		if absf(pp.x - pos.x) > B.DIGGER_SENSE_CELLS * t or absf(pp.y - pos.y) > B.DIGGER_SENSE_ROWS * t or absf(pp.x - pos.x) < 2.0:
			dig = 0
			return
		facing = 1 if pp.x > pos.x else -1
		var ahead := pos + Vector2(facing * B.DIGGER_SPEED * B.DT, 0)
		if not world.collides(rect_at(ahead)):
			pos = ahead
			dig = 0
			return
		var front := Vector2i(int(floorf((pos.x + facing * (size().x / 2.0 + 1.0)) / t)), int(floorf((pos.y - 1.0) / t)))
		if world.grid.mat(front.x, front.y) != Grid.DIRT:
			dig = 0
			return
		dig += 1
		if dig >= B.DIG_TICKS:
			dig = 0
			world.dig(front)

	## 近ければ自分の胸へ飛ぶ。遠ければ home で上下に揺れる。マス目には入らない(軸ごとに止まる)。
	func _fly(world: RefCounted) -> void:
		var t := float(B.TILE_PX)
		var target: Vector2 = world.player.pos - Vector2(0, B.PLAYER_H / 2.0 - size().y / 2.0)
		var v := Vector2.ZERO
		if not world.player.down and target.distance_to(pos) < B.BAT_SENSE_CELLS * t:
			v = (target - pos).limit_length(B.BAT_SPEED * B.DT)
			facing = 1 if v.x >= 0.0 else -1
		else:
			var phase := float(world.tick % B.BAT_BOB_TICKS) / B.BAT_BOB_TICKS
			v = Vector2(0, home.y + sin(phase * TAU) * B.BAT_BOB_PX - pos.y)
		for d: Vector2 in [Vector2(v.x, 0), Vector2(0, v.y)]:
			if d != Vector2.ZERO and not world.collides(rect_at(pos + d)):
				pos += d

	## 向きの側に自分が居れば、TURRET_TELEGRAPH_TICKS 光ってから横へ撃つ。
	func _turret_fire(world: RefCounted) -> void:
		cooldown = maxi(cooldown - 1, 0)
		if tell > 0:
			tell -= 1
			if tell == 0:
				var c := pos - Vector2(0, size().y / 2.0)
				world.spawn_shot(self, c + Vector2(facing * size().x / 2.0, 0), Vector2(facing * B.SHOT_SPEED, 0))
				cooldown = B.TURRET_COOLDOWN_TICKS
			return
		if cooldown == 0 and _sees(world, B.TURRET_RANGE_CELLS, B.TURRET_RANGE_ROWS, true):
			tell = B.TURRET_TELEGRAPH_TICKS
			world.enemy_warn(self)

	## 自分の方を向き、近ければ BOMBER_TELEGRAPH_TICKS 振りかぶってから、自分の所へ届くように樽を投げる。
	func _bomber(world: RefCounted) -> void:
		cooldown = maxi(cooldown - 1, 0)
		var pp: Vector2 = world.player.pos
		if tell == 0 and absf(pp.x - pos.x) > 1.0:
			facing = 1 if pp.x > pos.x else -1
		if tell > 0:
			tell -= 1
			if tell == 0:
				var from := pos - Vector2(0, size().y)
				var flight := 2.0 * B.BOMBER_THROW_VY / B.GRAVITY
				var vx := clampf((pp.x - from.x) / flight, -B.BOMBER_THROW_MAX_VX, B.BOMBER_THROW_MAX_VX)
				world.throw_barrel(self, from, Vector2(vx, -B.BOMBER_THROW_VY))
				cooldown = B.BOMBER_COOLDOWN_TICKS
			return
		if cooldown == 0 and _sees(world, B.BOMBER_RANGE_CELLS, B.BOMBER_RANGE_CELLS, false):
			tell = B.BOMBER_TELEGRAPH_TICKS
			world.enemy_warn(self)

	## boss_1: ふらつき → 突進(ぶつかるまで)→ 予兆 → 寄る、の順に見る。自分が近いと BOSS1_TELEGRAPH_TICKS 光ってから向きの方へ突進し、
	## 壁・柱・地形にぶつかると BOSS1_STUN_TICKS ふらつく(world.boss_bump が吊り岩を戻す)。ふらつきが明けたら BOSS1_COOLDOWN_TICKS は突進しない。
	func _boss_1(world: RefCounted) -> void:
		cooldown = maxi(cooldown - 1, 0)
		if stun > 0:
			stun -= 1
			if stun == 0:
				cooldown = B.BOSS1_COOLDOWN_TICKS
			return
		if charging:
			var ahead := pos + Vector2(facing * B.BOSS1_CHARGE_SPEED * B.DT, 0)
			if world.collides(rect_at(ahead)):
				charging = false
				stun = B.BOSS1_STUN_TICKS
				world.boss_bump(self)
			else:
				pos = ahead
			return
		if tell > 0:
			tell -= 1
			if tell == 0:
				charging = true
			return
		var pp: Vector2 = world.player.pos
		if absf(pp.x - pos.x) > 2.0:
			facing = 1 if pp.x > pos.x else -1
		if cooldown == 0 and _sees(world, B.BOSS1_RANGE_CELLS, B.BOSS1_RANGE_ROWS, false):
			tell = B.BOSS1_TELEGRAPH_TICKS
			world.enemy_warn(self)
			return
		var ahead := pos + Vector2(facing * B.BOSS1_WALK_SPEED * B.DT, 0)
		if absf(pp.x - pos.x) > size().x / 2.0 and not world.collides(rect_at(ahead)):
			pos = ahead

	## 自分が cols 列・rows 段の中に居るか(front_only なら向きの側だけ)。倒れている自分は見ない。
	func _sees(world: RefCounted, cols: int, rows: int, front_only: bool) -> bool:
		if world.player.down or world.state() != "play":
			return false
		var t := float(B.TILE_PX)
		var pc: Vector2 = world.player.pos - Vector2(0, B.PLAYER_H / 2.0)
		var c := pos - Vector2(0, size().y / 2.0)
		if front_only and signf(pc.x - c.x) != float(facing):
			return false
		return absf(pc.x - c.x) <= cols * t and absf(pc.y - c.y) <= (rows + 0.5) * t


## 面の json の敵 1 つ(stage_store が検査した物)から作る。
static func make(id: int, e: Dictionary) -> Enemy:
	var t := float(B.TILE_PX)
	var cell: Vector2i = e["cell"]
	var en := Enemy.new()
	en.id = id
	en.kind = e["kind"]
	en.static_ = e.get("static", false)
	en.hp = B.BOSS1_HP if en.kind == "boss_1" else B.ENEMY_HP.get(en.kind, 0)
	en.pos = Vector2((cell.x + 0.5) * t, (cell.y + 1) * t)
	if en.kind == "bat":
		en.pos.y -= (t - en.size().y) / 2.0  # マスの真ん中に浮かぶ
	if en.kind == "turret":
		en.facing = int(e.get("facing", -1))
		en.wall = cell - Vector2i(en.facing, 0)
		en.attached = true
		en.pos.y -= (t - en.size().y) / 2.0
	en.home = en.pos
	return en
