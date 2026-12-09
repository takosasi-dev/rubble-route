# BGM(Phase 4。区域ごとに 1 曲、tools/gen_bgm.py が作る WAV): 曲の長さ・繰り返しの継ぎ目が切れない(頭と尻の振幅が 0 近く)・鳴っている(無音でない)・
# 区域ごとに違う曲・読んだ後に頭から尻までの繰り返しが付く・同じ曲は鳴らし直さない・止める。音は鳴らして確かめない(窓なし)。
extends "res://tests/suite.gd"

const Bgm := preload("res://audio/bgm.gd")
const MIN_SEC := 20.0  # 短すぎると繰り返しが耳に付く
const MAX_SEC := 60.0  # 長すぎると exe が重くなる(1 曲 22050 Hz・16bit で 1 秒 44 KB)
const EDGE := 8  # 頭と尻のこのサンプル数を見る
const NEAR_ZERO := 328  # 0 近く = 最大の 1%(16bit)


## WAV の中身: {rate, channels, bits, samples: PackedInt32Array}。読めなければ空。
func _read(path: String) -> Dictionary:
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 44 or b.slice(0, 4).get_string_from_ascii() != "RIFF" or b.slice(8, 12).get_string_from_ascii() != "WAVE":
		return {}
	var out := {}
	var i := 12
	while i + 8 <= b.size():
		var id := b.slice(i, i + 4).get_string_from_ascii()
		var n := b.decode_u32(i + 4)
		if id == "fmt ":
			out["channels"] = b.decode_u16(i + 10)
			out["rate"] = b.decode_u32(i + 12)
			out["bits"] = b.decode_u16(i + 22)
		elif id == "data":
			var s := PackedInt32Array()
			s.resize(n / 2)
			for k in n / 2:
				s[k] = b.decode_s16(i + 8 + k * 2)
			out["samples"] = s
		i += 8 + n + (n & 1)
	return out


func test_songs_length_seam_and_loudness() -> bool:
	var seen := {}
	for area in range(1, 5):
		var path := Bgm.path_of("area%d" % area)
		ok(FileAccess.file_exists(path), "曲がある(python tools/gen_bgm.py): %s" % path)
		var w := _read(path)
		if w.is_empty() or not w.has("samples"):
			ok(false, "WAV を読めない: %s" % path)
			continue
		eq([w["channels"], w["bits"]], [1, 16], "area%d はモノラル 16bit" % area)
		var s: PackedInt32Array = w["samples"]
		var sec: float = float(s.size()) / w["rate"]
		ok(sec >= MIN_SEC and sec <= MAX_SEC, "area%d の長さ %.1f 秒(%d〜%d 秒)" % [area, sec, MIN_SEC, MAX_SEC])
		var head := 0
		var tail := 0
		for k in EDGE:
			head = maxi(head, absi(s[k]))
			tail = maxi(tail, absi(s[s.size() - 1 - k]))
		ok(head <= NEAR_ZERO and tail <= NEAR_ZERO, "area%d の繰り返しの頭 %d と尻 %d が 0 近く(%d 以下)" % [area, head, tail, NEAR_ZERO])
		ok(absi(s[s.size() - 1] - s[0]) <= NEAR_ZERO, "area%d の尻から頭へ飛ばない" % area)
		var peak := 0
		for v in s:
			peak = maxi(peak, absi(v))
		ok(peak >= 8000, "area%d は鳴っている(最大 %d)" % [area, peak])
		var key := hash(s)
		ok(not seen.has(key), "area%d は他の区域と違う曲" % area)
		seen[key] = true
		# 読んだ後に、頭から尻までの繰り返しが付く
		var st := Bgm.load_loop("area%d" % area)
		ok(st != null, "area%d を読める(取り込み済み)" % area)
		if st != null:
			eq(st.loop_mode, AudioStreamWAV.LOOP_FORWARD, "area%d は繰り返す" % area)
			eq(st.loop_begin, 0, "繰り返しの頭は 0")
			ok(absi(st.loop_end - s.size()) <= 1, "area%d の繰り返しの尻は曲の尻(%d / %d)" % [area, st.loop_end, s.size()])
	return true


func test_play_same_area_does_not_restart_and_stop() -> bool:
	var b: Bgm = Bgm.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(b)
	b.play_area(2)
	eq(b.track, "area2", "区域 2 の曲")
	var first: AudioStream = b.player.stream
	b.play_area(2)
	ok(b.player.stream == first, "同じ区域では鳴らし直さない")
	b.play_area(3)
	eq(b.track, "area3", "区域が変わると曲を替える")
	b.play_area(9)
	eq(b.track, "", "無い区域の曲は鳴らさない")
	b.play_area(1)
	b.stop()
	eq(b.track, "", "止める")
	b.free()
	return true
