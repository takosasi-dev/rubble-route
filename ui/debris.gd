# 破片(見た目だけの粒。物理エンジンは使わない、仕様書 §3)。マスが壊れた events ごとに CPUParticles2D を 1 つ出し、終われば消す。
# 絵は Phase 0 の台本で割った破片のシート(assets/sprites/debris.png の 土・れんが の行)。石とガラスは れんが の形を材料の色に寄せる(材料ごとの破片は Phase 5)。
extends Node2D

const B := preload("res://core/balance.gd")
const Kit := preload("res://ui/kit.gd")
const Sprites := preload("res://ui/sprites.gd")
const ROW := {1: "dirt", 2: "brick", 3: "brick", 4: "brick"}  # 材料 → 使う行
const TINT := {1: Color.WHITE, 2: Color.WHITE, 3: Color("#C8C8C8"), 4: Color("#BFEFFF")}

var spawned := 0  # 出した数(smoke が読む)
var _tex := {}  # 行の名前 → 6 コマを横に並べた ImageTexture
var _frames := 6


func _ready() -> void:
	var text := FileAccess.get_file_as_string(Sprites.DIR.path_join("debris.json"))
	var doc: Variant = JSON.parse_string(text)
	var sheet := load(Sprites.DIR.path_join("debris.png")) as Texture2D
	if typeof(doc) != TYPE_DICTIONARY or sheet == null:
		return
	var img := sheet.get_image()
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	for row: String in ["dirt", "brick"]:
		var fr: Array = doc["animations"][row]["frames"]
		_frames = fr.size()
		var r := Rect2i(int(fr[0]["x"]), int(fr[0]["y"]), int(fr[0]["w"]) * fr.size(), int(fr[0]["h"]))
		_tex[row] = ImageTexture.create_from_image(img.get_region(r))


## 壊れたマス cell(材料 mat)の真ん中から破片を飛ばす。
func burst(cell: Vector2, mat: int) -> void:
	if not ROW.has(mat) or not _tex.has(ROW[mat]):
		return
	var p := CPUParticles2D.new()
	var m := CanvasItemMaterial.new()
	m.particles_animation = true
	m.particles_anim_h_frames = _frames
	m.particles_anim_v_frames = 1
	m.particles_anim_loop = false
	p.material = m
	p.texture = _tex[ROW[mat]]
	p.amount = B.DEBRIS_PER_TILE
	p.lifetime = B.DEBRIS_LIFETIME
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector2(0, -1)
	p.spread = 75.0
	p.initial_velocity_min = 120.0
	p.initial_velocity_max = 280.0
	p.gravity = Vector2(0, 1400)
	p.angular_velocity_min = -360.0
	p.angular_velocity_max = 360.0
	p.scale_amount_min = 0.3
	p.scale_amount_max = 0.5
	p.anim_offset_min = 0.0
	p.anim_offset_max = 1.0
	p.color = TINT[mat]
	p.position = (cell + Vector2(0.5, 0.5)) * B.TILE_PX
	add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
	spawned += 1
