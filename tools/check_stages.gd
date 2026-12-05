# 同梱の全部の面(data/stages/<区域>/*.json)を読み込み、面の json の検査・面の作りの決まり(R-2)・出口の検査 §9.8 の 1・2 を通るか見る(AC-2)。
# 実行: python tools/gd.py run res://tools/check_stages.gd   全部通れば CHECK_OK、通らない面は CHECK_NG の行と終了コード 1。
extends SceneTree

const B := preload("res://core/balance.gd")
const StageStore := preload("res://core/stage_store.gd")
const ROOT := "res://data/stages"


func _initialize() -> void:
	var bad := 0
	var n := 0
	for dir: String in DirAccess.get_directories_at(ROOT):
		for f: String in DirAccess.get_files_at(ROOT.path_join(dir)):
			if not f.ends_with(".json"):
				continue
			n += 1
			var r := StageStore.load_stage(ROOT.path_join(dir).path_join(f))
			if r["ok"]:
				var st: Dictionary = r["stage"]
				print("CHECK %s/%s ok(%d × %d、敵 %d・樽 %d・宝石 %d・チェックポイント %d、支えまで最大 %d 歩 / 上限 %d)" % [dir, f, st["w"], st["h"],
					st["enemies"].size(), st["barrels"].size(), st["gems_total"], st["checkpoints"].size(),
					StageStore.support_steps(st)["steps"], B.SUPPORT_MAX_STEPS])
			else:
				bad += 1
				print("CHECK_NG %s/%s: %s" % [dir, f, r["error"]])
	if bad == 0 and n > 0:
		print("CHECK_OK %d 面" % n)
	quit(1 if bad > 0 or n == 0 else 0)
