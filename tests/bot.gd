# 1-1 を通しで遊ぶ bot(入力の列を作る): 右へ歩き、前のマスが壊せるなら叩く(石は溜め叩き)。塊が揺れて・落ちている間は待つ。
# 進めなくなったら跳ぶ。押した入力は world.bits_from_input で記録し、tests/make_replay.gd が data/replays/1-1.json に書く。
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
	var last_x := world.player.pos.x
	var still := 0
	for i in max_ticks:
		if world.state() != "play":
			break
		var inp := {"x": 0, "up": false, "down": false, "jump": false, "smash": false}
		if hold > 0:
			hold -= 1
			inp["smash"] = hold > 0
		elif not world.chunks.list.is_empty() or world.hitstop_left > 0:
			pass  # 塊が揺れている・落ちている間は待つ
		else:
			var t: Dictionary = world.player.targets(world, "front", false)
			var c: Vector2i = t["cells"][0]
			var m := world.grid.mat(c.x, c.y)
			if Grid.breakable(m) and world.player.smash_cd == 0:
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
			log.append(e)
		still = still + 1 if absf(world.player.pos.x - last_x) < 0.5 and inp["x"] != 0 else 0
		last_x = world.player.pos.x
	return {"inputs": inputs, "events": log}
