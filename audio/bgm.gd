# BGM の再生(区域ごとに 1 曲。tools/gen_bgm.py が作る assets/bgm/area<N>.wav)。読んだ WAV に、頭から尻までの繰り返しをコードで付ける。
# 同じ曲を続けて頼まれたら鳴らし直さない(面のやり直しで頭に戻さない)。曲が無い・読めない時は鳴らさずに続ける。大きさは balance の BGM_DB と主の音量。
extends Node

const B := preload("res://core/balance.gd")

var track := ""  # 鳴らしている曲の名前(無ければ空。smoke とテストが見る)
var player := AudioStreamPlayer.new()


func _ready() -> void:
	add_child(player)


static func path_of(name: String) -> String:
	return "res://assets/bgm/%s.wav" % name


## 曲を読み、頭から尻まで繰り返すようにする。読めなければ null。
static func load_loop(name: String) -> AudioStreamWAV:
	if not ResourceLoader.exists(path_of(name)):
		return null
	var s := load(path_of(name)) as AudioStreamWAV
	if s != null:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = int(round(s.get_length() * s.mix_rate))
	return s


func play_area(area: int) -> void:
	var name := "area%d" % area
	if name == track:
		return
	var s := load_loop(name)
	if s == null:
		stop()
		return
	track = name
	player.stream = s
	player.volume_db = B.BGM_DB
	player.play()


func stop() -> void:
	track = ""
	player.stop()
