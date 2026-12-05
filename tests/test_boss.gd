# ボス 1(区域 1、担当の案)を tick の単位で確かめる: 予兆の最短(突進の前に必ず BOSS1_TELEGRAPH_TICKS)・ぶつかるとふらつき吊り岩が戻る・
# 落ちてきた塊でだけ削れる(叩く・樽では減らない。当たった塊は砕ける)・ボスが居る間は出口が開かない・やり直すと予兆から出し直す・bot が倒して出口へ。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const K := preload("res://tests/stage_kit.gd")
const Grid := preload("res://core/grid.gd")
const World := preload("res://core/world.gd")
const StageStore := preload("res://core/stage_store.gd")
const Bot := preload("res://tests/bot.gd")
const PATH := "res://data/stages/1/boss.json"


func _world() -> World:
	return World.new(StageStore.load_stage(PATH)["stage"], 1)


func _boss(w: World) -> RefCounted:
	for e: RefCounted in w.enemies:
		if e.is_boss():
			return e
	return null


func test_bot_beats_boss_and_exits() -> bool:
	var w := _world()
	var res := Bot.play_boss(w, 120 * 120)
	var ev: Array = res["events"]
	eq(w.state(), "clear", "bot がボスを倒して出口に着く")
	eq(K.of_type(ev, "boss_hit").size(), B.BOSS1_HP, "塊が %d 回当たって倒れる" % B.BOSS1_HP)
	ok(K.of_type(ev, "enemy_down").any(func(e: Dictionary) -> bool: return e["kind"] == "boss_1" and e["by"] == "crush"), "崩れで倒れる")
	ok(K.of_type(ev, "refill").size() >= 1, "ぶつかると吊り岩が戻る(落とせる塊が尽きない)")
	eq(K.of_type(ev, "chunk_land").size(), 0, "ボスに当たった塊は砕ける(着地しない)")
	# 予兆の最短: どの突進(ぶつかった)も、その前の予兆から BOSS1_TELEGRAPH_TICKS 以上
	var last_warn := -100000
	for e: Dictionary in ev:
		if e["type"] == "enemy_warn":
			last_warn = e["tick"]
		elif e["type"] == "boss_bump":
			ok(e["tick"] - last_warn >= B.BOSS1_TELEGRAPH_TICKS, "突進の前に予兆 %d tick 以上(%d)" % [B.BOSS1_TELEGRAPH_TICKS, e["tick"] - last_warn])
	return true


func test_charge_waits_for_telegraph_tick_by_tick() -> bool:
	var w := _world()
	var boss := _boss(w)
	var warned_at := -1
	for i in 600:
		w.step(K.in_())
		for e: Dictionary in w.events():
			if e["type"] == "enemy_warn":
				warned_at = w.tick
		if boss.charging:
			ok(warned_at > 0 and w.tick - warned_at >= B.BOSS1_TELEGRAPH_TICKS, "突進は予兆の %d tick 後から(%d)" % [B.BOSS1_TELEGRAPH_TICKS, w.tick - warned_at])
			return true
	ok(false, "600 tick の間に突進しない")
	return true


func test_smash_and_barrel_do_not_hurt_boss() -> bool:
	var w := _world()
	var boss := _boss(w)
	boss.cooldown = 100000  # 突進させない
	w.player.pos = boss.pos + Vector2(-80, 0)
	w.player.facing = 1
	var ev := K.smash(w, 1)
	eq(boss.hp, B.BOSS1_HP, "叩いても減らない")
	ok(K.of_type(ev, "enemy_block").size() == 1, "叩くと弾かれる(enemy_block)")
	w.barrels.append({"id": 99, "pos": boss.pos + Vector2(60, 0), "vel": Vector2.ZERO, "thrown": false, "fuse": 1})
	ev = K.idle(w, 3)
	ok(K.of_type(ev, "explode").size() == 1, "樽が爆発する")
	eq(boss.hp, B.BOSS1_HP, "樽でも減らない")
	ok(w.boss_alive(), "ボスは残る")
	return true


func test_exit_stays_closed_while_boss_alive() -> bool:
	var w := _world()
	var boss := _boss(w)
	boss.cooldown = 100000
	w.player.pos = World._feet(w.exit_cell)
	K.idle(w, 30)
	eq(w.state(), "play", "ボスが居る間は出口に立っても終わらない")
	eq(w.snapshot()["exit_open"], false, "snapshot の exit_open は偽")
	w.enemies.erase(boss)
	K.idle(w, 2)
	eq(w.state(), "clear", "ボスが居なければ出口で終わる")
	return true


func test_chunk_hit_shatters_and_refill_restores() -> bool:
	var w := _world()
	var boss := _boss(w)
	boss.cooldown = 100000
	boss.pos.x = 5.5 * B.TILE_PX  # 左の吊り岩(列 4〜6)の真下
	var before := w.grid.count(Grid.BRICK)
	w.debug_hit(Vector2i(3, 9), false)  # 導火線の下の端
	var ev := K.idle(w, 200)
	var hit := K.of_type(ev, "boss_hit")
	eq(hit.size(), 1, "1 つの塊で削るのは 1 回")
	eq(boss.hp, B.BOSS1_HP - 1, "体力 −1")
	eq(K.of_type(ev, "chunk_land").size(), 0, "当たった塊は着地しない(砕ける)")
	eq(w.grid.count(Grid.BRICK), before - 6, "吊り岩の 6 マスが無くなる")
	ok(w.chunks.list.is_empty(), "塊は残らない")
	# ぶつかると戻る(自分は左の外に居て重ならない)
	w.boss_bump(boss)
	ev = w.events()
	eq(w.grid.count(Grid.BRICK), before, "吊り岩が戻る")
	eq(w.grid.mat(3, 9), Grid.GLASS, "導火線も戻る")
	ok(K.of_type(ev, "refill").size() == 1 and K.of_type(ev, "chunk_warn").is_empty(), "戻した岩は支えがあって落ちない")
	return true


func test_restart_redoes_telegraph() -> bool:
	var w := _world()
	var boss := _boss(w)
	for i in 1200:
		w.step(K.in_())
		if boss.tell > 0:
			break
	ok(boss.tell > 0, "予兆を出している")
	var r := {"x": 0, "up": false, "down": false, "jump": false, "smash": false, "restart": true}
	for i in B.RESTART_HOLD_TICKS:
		w.step(r)
	var b2 := _boss(w)
	ok(b2.tell == 0 and not b2.charging, "やり直すとボスは予兆から出し直す")
	eq(b2.hp, B.BOSS1_HP, "体力は最初に戻る")
	return true
