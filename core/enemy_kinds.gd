# 敵 6 種(仕様書 §9.9): walker 歩く / digger 土を掘って近づく / bat 飛ぶ / turret 壁に付いて撃つ / armored 歩く(崩れでしか倒れない)/ bomber 樽を投げる。
# ボス(区域ごと。担当の案。どれも崩れでしか削れない world): boss_1 突進して壁・柱にぶつかりふらつく / boss_2 跳んで自分の手前に降り、地面を揺らして休む /
# boss_3 地中にもぐって自分の足元へ進み、地面が揺れてから突き上げて休む / boss_4 床を往復し、壊せるマスは掘り抜き、金属・岩盤にぶつかると少し止まる。近いと横へ撃つ。
# 位置 pos は足元の真ん中(px)。当たりは balance の ENEMY_SIZE(絵からは作らない)。撃つ・投げる・突進・跳ぶ・突き上げは、必ず予兆(TELEGRAPH)を出してから。
# 倒す・当たる・潰すは world が決める。ここは動きと、world に頼む事(掘る・撃つ・投げる・ぶつかった)だけ。変数は値だけ(world._clone が写す)。
extends RefCounted

const B := preload("res://core/balance.gd")
const Grid := preload("res://core/grid.gd")
const KINDS := ["walker", "digger", "bat", "turret", "armored", "bomber", "boss_1", "boss_2", "boss_3", "boss_4"]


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
	var charging := false  # boss_1 が突進している・boss_2 が跳んでいる
	var stun := 0  # ボスがぶつかってふらついている・降りて休んでいる残り
	var vx := 0.0  # boss_2 の跳ぶ横の速さ
	var under := false  # boss_3 が地中に居る(見えない・当たらない・潰れない)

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

	## 当たる・叩ける・潰れる(地中の boss_3 は偽)
	func solid() -> bool:
		return not under

	## 1 tick。world に落ちて着地した(turret が壁を失って落ちた)時に true を返す。
	func update(world: RefCounted) -> bool:
		match kind:
			"bat":
				_fly(world)
				return false
			"boss_2":
				_boss_2(world)
				return false
			"boss_3":
				_boss_3(world)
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
			"boss_4":
				_boss_4(world)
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

	## boss_2(大石蛙): 跳んでいる間は横へ進み(壁で止まる)、降りたら world.boss_land(地面の揺れ・吊り岩の戻し)と BOSS2_REST_TICKS 休む。
	## 休みが明けて BOSS2_COOLDOWN_TICKS の後、近ければ BOSS2_TELEGRAPH_TICKS かがんでから、自分の手前(BOSS2_LAND_GAP_PX)を目がけて跳ぶ。
	func _boss_2(world: RefCounted) -> void:
		cooldown = maxi(cooldown - 1, 0)
		if charging:
			var ahead := pos + Vector2(vx * B.DT, 0)
			if world.collides(rect_at(ahead)):
				vx = 0.0
			else:
				pos = ahead
			_fall(world)
			if grounded:
				charging = false
				vx = 0.0
				stun = B.BOSS2_REST_TICKS
				world.boss_land(self)
			return
		_fall(world)
		if not grounded:
			return
		if stun > 0:
			stun -= 1
			if stun == 0:
				cooldown = B.BOSS2_COOLDOWN_TICKS
			return
		if tell > 0:
			tell -= 1
			if tell == 0:
				_leap(world)
			return
		var pp: Vector2 = world.player.pos
		if absf(pp.x - pos.x) > 2.0:
			facing = 1 if pp.x > pos.x else -1
		if cooldown == 0 and _sees(world, B.BOSS2_RANGE_CELLS, B.BOSS2_RANGE_ROWS, false):
			tell = B.BOSS2_TELEGRAPH_TICKS
			world.enemy_warn(self)

	## 自分の手前に降りるように跳ぶ(自分の上には降りない)。同じ高さに戻るまでの時間で横の速さを決める。
	func _leap(world: RefCounted) -> void:
		var pp: Vector2 = world.player.pos
		var dir := 1 if pp.x > pos.x else -1
		var target := pp.x - dir * (size().x / 2.0 + B.BOSS2_LAND_GAP_PX)
		var flight := 2.0 * B.BOSS2_JUMP_VY / B.GRAVITY
		vx = clampf((target - pos.x) / flight, -B.BOSS2_JUMP_MAX_VX, B.BOSS2_JUMP_MAX_VX)
		facing = dir
		vy = -B.BOSS2_JUMP_VY
		grounded = false
		charging = true
		world.boss_event(self, "boss_leap")

	## boss_3(大土竜): 地上で BOSS3_REST_TICKS 休む → もぐる(見えない・当たらない)→ 地中を自分の足元へ進む →
	## 着いたら(もぐってから BOSS3_UNDER_MIN_TICKS 以上)、出られる所を選んで BOSS3_TELEGRAPH_TICKS 地面を揺らし → 突き上げて地上へ(その時に重なっていれば当たる)。
	## 地中の間は高さを変えない(最初に置いた床の高さ)。
	func _boss_3(world: RefCounted) -> void:
		cooldown = maxi(cooldown - 1, 0)
		if not under:
			if stun > 0:
				stun -= 1
				return
			under = true
			cooldown = B.BOSS3_UNDER_MIN_TICKS
			world.boss_event(self, "boss_dive")
			return
		if tell > 0:
			tell -= 1
			if tell == 0:
				under = false
				stun = B.BOSS3_REST_TICKS
				world.boss_event(self, "boss_emerge")
				world.boss_bump(self)  # 突き上げで地面が揺れ、吊り岩が戻る
			return
		if world.player.down or world.state() != "play":
			return
		var px: float = world.player.pos.x
		var t := float(B.TILE_PX)
		if absf(px - pos.x) > t / 2.0:
			pos.x += clampf(px - pos.x, -B.BOSS3_DIG_SPEED * B.DT, B.BOSS3_DIG_SPEED * B.DT)
			facing = 1 if px > pos.x else -1
			return
		if cooldown > 0:
			return
		# 出られる所: 自分の足元から左右へ半マスずつ(面の真ん中の側を先に)、地形に重ならない所(柱の上に居れば柱の内側の横)
		var inward := 1 if px < world.grid.w * t / 2.0 else -1
		for k in range(0, B.BOSS3_EMERGE_SEARCH_CELLS * 4 + 1):
			var dx := (k + 1) / 2 * (t / 2.0) * (inward if k % 2 == 1 else -inward)
			var p := Vector2(px + dx, pos.y)
			if not world.collides(rect_at(p)):
				pos = p
				tell = B.BOSS3_TELEGRAPH_TICKS
				world.enemy_warn(self)
				return

	## boss_4(鉄の掘削機): 床を往復する。前の壊せるマスは掘り抜き(world.drill)、金属・岩盤にぶつかると向きを変えて BOSS4_STUN_TICKS 止まる(world.boss_bump)。
	## 近い(同じ高さ)と BOSS4_TELEGRAPH_TICKS 光って止まってから、左右へ 1 発ずつ撃つ。
	func _boss_4(world: RefCounted) -> void:
		cooldown = maxi(cooldown - 1, 0)
		if stun > 0:
			stun -= 1
			return
		if tell > 0:
			tell -= 1
			if tell == 0:
				var c := pos - Vector2(0, size().y / 2.0)
				for d: int in [-1, 1]:
					world.spawn_shot(self, c + Vector2(d * size().x / 2.0, 0), Vector2(d * B.SHOT_SPEED, 0))
				cooldown = B.BOSS4_COOLDOWN_TICKS
			return
		if cooldown == 0 and _sees(world, B.BOSS4_RANGE_CELLS, B.BOSS4_RANGE_ROWS, false):
			tell = B.BOSS4_TELEGRAPH_TICKS
			world.enemy_warn(self)
			return
		var ahead := pos + Vector2(facing * B.BOSS4_SPEED * B.DT, 0)
		if not world.collides(rect_at(ahead)):
			pos = ahead
			return
		var t := float(B.TILE_PX)
		var ar := rect_at(ahead)
		var fx := int(floorf(ar.position.x / t)) if facing < 0 else int(floorf((ar.end.x - 0.001) / t))  # 進もうとして重なった列
		var cells: Array = []
		var hard := false
		for y in range(int(floorf((pos.y - size().y) / t)), int(floorf((pos.y - 1.0) / t)) + 1):
			var m: int = world.mat_at(Vector2i(fx, y))
			if Grid.breakable(m):
				cells.append(Vector2i(fx, y))
			elif m != Grid.EMPTY:
				hard = true
		if not cells.is_empty() and not hard:
			world.drill(cells)
		else:
			facing = -facing
			stun = B.BOSS4_STUN_TICKS
			world.boss_bump(self)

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
	en.hp = B.BOSS_HP.get(en.kind, B.ENEMY_HP.get(en.kind, 0))
	if en.kind == "boss_3":
		en.stun = B.BOSS3_REST_TICKS  # 最初は地上で休んでから、もぐる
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
