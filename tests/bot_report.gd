# bot に面を遊ばせて、通れたか・かかった時間・当たった回数・倒れた回数・倒した敵・出た events の数を 1 面 1 行で出す(面を作る時の下見)。
# 実行: python tools/gd.py run res://tests/bot_report.gd [面の id か res:// の json ...](無ければ並びの全部の面)
extends SceneTree

const B := preload("res://core/balance.gd")
const World := preload("res://core/world.gd")
const StageStore := preload("res://core/stage_store.gd")
const Bot := preload("res://tests/bot.gd")


func _initialize() -> void:
	var want := Array(OS.get_cmdline_user_args())
	var jobs: Array = []
	for a: Dictionary in StageStore.areas():
		for s: Dictionary in a["stages"]:
			if want.is_empty() or s["id"] in want:
				jobs.append(s)
	for w: String in want:
		if w.begins_with("res://"):
			jobs.append({"id": w.get_base_dir().get_file() + "/" + w.get_file(), "path": w, "boss": w.get_file().begins_with("boss")})
	var bad := 0
	for s: Dictionary in jobs:
		var r := StageStore.load_stage(s["path"])
		if not r["ok"]:
			print("BOT %s 読めない: %s" % [s["id"], r["error"]])
			bad += 1
			continue
		var w := World.new(r["stage"], 1)
		var res := Bot.play_boss(w, 120 * 240) if s["boss"] else Bot.play(w, 120 * 240)
		var count := {}
		var downs := {}
		for e: Dictionary in res["events"]:
			count[e["type"]] = int(count.get(e["type"], 0)) + 1
			if e["type"] == "enemy_down":
				var k: String = e["kind"] + "/" + e["by"]
				downs[k] = int(downs.get(k, 0)) + 1
		var types := count.keys()
		types.sort()
		var ev := ", ".join(types.filter(func(k: String) -> bool: return not k in ["tile_changed", "smash"]).map(
			func(k: String) -> String: return "%s %d" % [k, count[k]]))
		print("BOT %s %s %.1f 秒(%d × %d)当たった %d・戻った %d 倒した %s 宝石 %d / %d | %s" % [s["id"], w.state(), w.tick * B.DT, w.grid.w, w.grid.h,
			int(count.get("hurt", 0)), int(count.get("respawn", 0)), downs, w.gems_taken.size(), w.gems_total, ev])
		if w.state() != "clear":
			bad += 1
			var p := w.player
			print("    止まった所: 自分 (%.1f, %.1f) マス、体力 %d" % [p.pos.x / B.TILE_PX, p.pos.y / B.TILE_PX, p.hp])
			var hurts: Array = res["events"].filter(func(e: Dictionary) -> bool: return e["type"] in ["hurt", "respawn"])
			for e: Dictionary in hurts.slice(0, 12):
				print("    %s tick %d 自分 %s" % [e["type"], e["tick"], e["at"]])
	quit(1 if bad else 0)
