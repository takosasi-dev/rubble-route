# 効果音の再生(仮の音。tools/gen_sfx.py が作る assets/sfx/*.wav)。プレイヤーを順繰りに使って重ねて鳴らす。
# 同じ音は同じフレームに 1 回だけ(共通 §4)。知らない名前・読めないファイルは音なしで続ける。
# 写し元: parry-duel の audio/sfx.gd(コミット df8197f)。Web の unlock を外し、同じフレームの重ねを止め、音ごとの音量の足しを付けた。
extends Node

const B := preload("res://core/balance.gd")
const NAMES: Array = ["hit", "break", "clank", "warn", "land", "crush", "hurt", "charge", "explode", "shot", "throw", "tell", "gem", "checkpoint"]
const VOICES := 8

var played := 0  # 再生を始めた回数(smoke が読む)
var _streams := {}
var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var _frame := -1
var _this_frame := {}


func _ready() -> void:
	for sound_name: String in NAMES:
		var path := "res://assets/sfx/" + sound_name + ".wav"
		if ResourceLoader.exists(path):
			var stream := load(path) as AudioStream
			if stream != null:
				_streams[sound_name] = stream
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		_voices.append(voice)


func play(sound_name: String, db: float = 0.0) -> void:
	if not _streams.has(sound_name):
		return
	var f := Engine.get_process_frames()
	if f != _frame:
		_frame = f
		_this_frame.clear()
	if _this_frame.has(sound_name):
		return
	_this_frame[sound_name] = true
	var voice := _voices[_next]
	_next = (_next + 1) % VOICES
	voice.stream = _streams[sound_name]
	voice.volume_db = B.SFX_DB + db
	voice.play()
	played += 1
