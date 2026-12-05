# 保存の読み書き(仕様書 §9.12・共通 §3)。区域の解放・面ごとの一番の記録(評価・時間)・集めた宝石の id・設定・キーの割り当てを user://save.json に持つ。
# 先頭に version。読めない・形が違う・version が違う時は、壊れた物を save.broken.json に退避して新しく始める(load_failed)。書けなくても止めない。
# 一番の記録は「評価が上、同じ評価なら時間が短い」(§9.10)。宝石は面ごとに、これまでに集めた id を合わせて持つ(FR-14)。設定は変えたらすぐ書く。
extends RefCounted

const B := preload("res://core/balance.gd")

const VERSION := 1
const GRADES := ["B", "A", "S"]  # 後ろほど上

var path: String
var data: Dictionary = {}
var load_failed := false  # 保存があったのに読めなかった(save.broken.json に退避した)
var write_failed := false


func _init(p_path: String = B.SAVE_PATH) -> void:
	path = p_path
	load_data()


static func default_settings() -> Dictionary:
	return {"volume": B.DEFAULT_VOLUME, "shake": B.DEFAULT_SHAKE, "flash": true}


static func defaults() -> Dictionary:
	return {"version": VERSION, "areas": [1], "stages": {}, "settings": default_settings(), "keys": {}}


func broken_path() -> String:
	return path.get_base_dir().path_join("save.broken.json") if path.get_file() == "save.json" else path.get_basename() + ".broken.json"


func load_data() -> void:
	data = defaults()
	load_failed = false
	if not FileAccess.file_exists(path):
		return
	var text := FileAccess.get_file_as_string(path)
	var read: Variant = parse(text)
	if read == null:
		load_failed = true
		var f := FileAccess.open(broken_path(), FileAccess.WRITE)
		if f != null:
			f.store_string(text)
			f.close()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return
	data = read


## 保存の文字を決まった形に直す。読めない・辞書でない・version が違う時は null。知らない欄は捨てる。
static func parse(text: String) -> Variant:
	var j := JSON.new()
	if j.parse(text) != OK or not (j.data is Dictionary):
		return null
	var v: Dictionary = j.data
	if not _is_num(v.get("version")) or int(v["version"]) != VERSION:
		return null
	var out := defaults()
	if v.get("areas") is Array:
		for a: Variant in v["areas"]:
			if _is_num(a) and int(a) >= 1 and not int(a) in out["areas"]:
				out["areas"].append(int(a))
	if v.get("stages") is Dictionary:
		for id: Variant in v["stages"]:
			var s: Variant = v["stages"][id]
			if not (id is String) or not (s is Dictionary):
				continue
			var rec := {"grade": "", "seconds": 0.0, "gems": []}
			if s.get("grade") in GRADES and _is_num(s.get("seconds")):
				rec["grade"] = s["grade"]
				rec["seconds"] = maxf(float(s["seconds"]), 0.0)
			if s.get("gems") is Array:
				for g: Variant in s["gems"]:
					if _is_num(g) and not int(g) in rec["gems"]:
						rec["gems"].append(int(g))
			out["stages"][id] = rec
	var st: Variant = v.get("settings")
	if st is Dictionary:
		if _is_num(st.get("volume")) and int(st["volume"]) >= 0 and int(st["volume"]) < B.VOLUME_STEPS.size():
			out["settings"]["volume"] = int(st["volume"])
		if _is_num(st.get("shake")) and int(st["shake"]) >= 0 and int(st["shake"]) < B.SHAKE_STEPS.size():
			out["settings"]["shake"] = int(st["shake"])
		if st.get("flash") is bool:
			out["settings"]["flash"] = st["flash"]
	if v.get("keys") is Dictionary:
		for action: Variant in v["keys"]:
			if action in B.REMAP_ACTIONS and _is_num(v["keys"][action]):
				out["keys"][action] = int(v["keys"][action])
	return out


static func _is_num(x: Variant) -> bool:
	return x is float or x is int


func save_data() -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	write_failed = f == null
	if f != null:
		f.store_string(JSON.stringify(data, "  ") + "\n")
		f.close()
	return not write_failed


func settings() -> Dictionary:
	return data["settings"]


func set_setting(key: String, value: Variant) -> void:
	data["settings"][key] = value
	save_data()


func set_key(action: String, keycode: int) -> void:
	data["keys"][action] = keycode
	save_data()


func clear_keys() -> void:
	data["keys"] = {}
	save_data()


func record(stage_id: String) -> Dictionary:
	return data["stages"].get(stage_id, {"grade": "", "seconds": 0.0, "gems": []})


func cleared(stage_id: String) -> bool:
	return record(stage_id)["grade"] != ""


func area_open(area: int) -> bool:
	return area in data["areas"]


## 面を出た時に呼ぶ(FR-14・FR-17・FR-18)。返す物: {new_best: 一番の記録を更新した, prev: 前の記録}。next_area があれば、その区域を開ける(ボスの面)。
func record_clear(stage_id: String, grade: String, seconds: float, gems: Array, next_area: int = 0) -> Dictionary:
	var prev: Dictionary = record(stage_id).duplicate(true)
	var rec: Dictionary = prev.duplicate(true)
	var better: bool = prev["grade"] == "" or GRADES.find(grade) > GRADES.find(prev["grade"]) \
		or (grade == prev["grade"] and seconds < float(prev["seconds"]))
	if better:
		rec["grade"] = grade
		rec["seconds"] = seconds
	for g: Variant in gems:
		if not int(g) in rec["gems"]:
			rec["gems"].append(int(g))
	rec["gems"].sort()
	data["stages"][stage_id] = rec
	if next_area > 0 and not next_area in data["areas"]:
		data["areas"].append(next_area)
	save_data()
	return {"new_best": better, "prev": prev}
