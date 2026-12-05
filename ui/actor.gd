# シートの絵を足元の点で立たせる AnimatedSprite2D。ノードの位置 = 足元。左向きは flip_h(足元の点も左右を返す)。
# 写し元: knock-chain の ui/actor.gd(コミット 242bcba)。
# 印(marks)の付いたコマに入ると mark を出す(演出の時刻合わせ用)。
extends AnimatedSprite2D

signal mark(name: String)

var sheet: Dictionary = {}
var frames_seen := 0  # コマが切り替わった回数(--smoke で「動いた」を確かめる)


func setup(data: Dictionary, anim: String, facing: int = 1) -> void:
	sheet = data
	sprite_frames = data["frames"]
	centered = false
	scale = Vector2.ONE * float(data["scale"])
	flip_h = facing < 0
	frame_changed.connect(_on_frame_changed)
	play(anim)
	_place()


## 動きと向きを変える(同じ動きなら続ける。restart で頭から)。
func show_anim(anim: String, facing: int, restart: bool = false) -> void:
	flip_h = facing < 0
	if restart or animation != anim:
		play(anim)
		frame = 0
	_place()


func _on_frame_changed() -> void:
	frames_seen += 1
	_place()
	for m: String in sheet["marks"][animation][frame]:
		mark.emit(m)


func _place() -> void:
	var pivot: Vector2 = sheet["pivots"][animation][frame]
	var size: Vector2 = sheet["size"][animation][frame]
	offset = Vector2(-(size.x - pivot.x) if flip_h else -pivot.x, -pivot.y)
