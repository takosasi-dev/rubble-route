# 面を通しで遊ぶ bot(入力の列を作る): 右へ歩き、前に倒せる敵か樽が居れば叩き、前のマスが壊せるなら叩く(石は溜め叩き)。塊が揺れて・落ちている間は待つ。
# 進めなくなったら跳ぶ。最初のチェックポイントの後に 1 回だけ restart を長押しして、地形の巻き戻しを通す。倒れたら core が戻すのを待つ。
# ボスの面(play_boss。区域 1〜4 とも同じ形の部屋): 左の柱に乗って待ち、ボスが柱の横で止まって・休んで(stun)いたら、上を叩いて導火線を割り、吊り岩を落とす。
# 倒したら右へ歩いて出口へ。押した入力は world.bits_from_input で記録し、tests/make_replay.gd が data/replays/<面>.json に書く。
extends RefCounted

const B := preload("res://core/balance.gd")
const Grid := preload("res://core/grid.gd")
const World := preload("res://core/world.gd")


## world を最大 max_ticks まで遊ぶ。返す物: {inputs: [入力の辞書], events: [{…, tick}]}
static func play(world: World, max_ticks: int) -> Dictionary:
	var inputs: Array = []
	var log: Array = []
	var hold := 0  # 叩くを押し続ける残り
	var jump_hold := 0
	var restart_hold := 0
	var restarted := false
	var broke_after_cp := false
	var last_x := world.player.pos.x
	var still := 0
	for i in max_ticks:
		if world.state() == "clear":
			break
		var inp := {"x": 0, "up": false, "down": false, "jump": false, "smash": false, "restart": false}
		if restart_hold > 0:
			restart_hold -= 1
			inp["restart"] = true
		elif not restarted and broke_after_cp:
			restarted = true
			restart_hold = B.RESTART_HOLD_TICKS
			inp["restart"] = true
		elif world.state() == "down":
			pass  # core がチェックポイントへ戻すのを待つ
		elif hold > 0:
			hold -= 1
			inp["smash"] = hold > 0
		elif not world.chunks.list.is_empty() or world.hitstop_left > 0:
			pass  # 塊が揺れている・落ちている間は待つ
		else:
			var t: Dictionary = world.player.targets(world, "front", false)
			var c: Vector2i = t["cells"][0]
			var m := world.grid.mat(c.x, c.y)
			if world.player.smash_cd == 0 and _target_in_front(world, t["rect"]):
				hold = 2
				inp["smash"] = true
			elif Grid.breakable(m) and world.player.smash_cd == 0:
				hold = B.CHARGE_TICKS + 4 if m == Grid.STONE else 2
				inp["smash"] = true
			else:
				inp["x"] = 1
				if jump_hold > 0:
					jump_hold -= 1
					inp["jump"] = true
				elif still > 30:
					jump_hold = 40
					still = 0
		world.step(inp)
		inputs.append(inp)
		for e: Dictionary in world.events():
			e["tick"] = world.tick
			e["at"] = world.player.pos / B.TILE_PX  # 下見(bot_report)で、どこで起きたかを見る
			log.append(e)
			if e["type"] == "tile_broken" and world.cp_index >= 0:
				broke_after_cp = true
		still = still + 1 if absf(world.player.pos.x - last_x) < 0.5 and inp["x"] != 0 else 0
		last_x = world.player.pos.x
	return {"inputs": inputs, "events": log}


## 前を叩く範囲に、叩いて倒せる敵か、点いていない樽が居るか。
static func _target_in_front(world: World, r: Rect2) -> bool:
	for e: RefCounted in world.enemies:
		if not e.smash_immune() and e.rect().intersects(r):
			return true
	for b: Dictionary in world.barrels:
		if b["fuse"] == 0 and not b["thrown"] and World._barrel_rect(b).intersects(r):
			return true
	return false


## ボスの面(1-B)。返す物は play と同じ。
static func play_boss(world: World, max_ticks: int) -> Dictionary:
	var inputs: Array = []
	var log: Array = []
	var t := float(B.TILE_PX)
	var tap := 0
	var still := 0
	var jump_hold := 0
	var last_x := world.player.pos.x
	for i in max_ticks:
		if world.state() == "clear":
			break
		var inp := {"x": 0, "up": false, "down": false, "jump": false, "smash": false, "restart": false}
		var p := world.player
		var boss: RefCounted = null
		for e: RefCounted in world.enemies:
			if e.is_boss():
				boss = e
		if boss != null:
			if not p.grounded or p.pos.y > 12.5 * t:  # 左の柱(列 3)の上へ
				inp["x"] = 1 if p.pos.x < 3.5 * t else -1
				inp["jump"] = p.pos.x > 1.5 * t and i % 40 < 30
			elif p.pos.x > 3.75 * t or p.pos.x < 3.25 * t:  # 柱の真ん中に立つ(上を叩くと列 3 の導火線に当たる)
				inp["x"] = -1 if p.pos.x > 3.5 * t else 1
			elif tap > 0:
				tap -= 1
				inp["up"] = true
				inp["smash"] = tap > 0
			elif boss.stun > 0 and absf(boss.pos.x - 3.5 * t) < 4.0 * t and world.chunks.list.is_empty() and p.smash_cd == 0 \
					and world.grid.mat(3, 9) == Grid.GLASS:  # ボスが柱の横(吊り岩の下)で止まって・休んでいる
				tap = 2
				inp["up"] = true
				inp["smash"] = true
		else:
			inp["x"] = 1
			if jump_hold > 0:
				jump_hold -= 1
				inp["jump"] = true
			elif still > 20:
				jump_hold = 40
				still = 0
		world.step(inp)
		inputs.append(inp)
		for e: Dictionary in world.events():
			e["tick"] = world.tick
			e["at"] = world.player.pos / B.TILE_PX  # 下見(bot_report)で、どこで起きたかを見る
			log.append(e)
		still = still + 1 if absf(world.player.pos.x - last_x) < 0.5 and inp["x"] != 0 else 0
		last_x = world.player.pos.x
	return {"inputs": inputs, "events": log}
