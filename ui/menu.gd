# 画面(タイトル・区域選択・結果・設定・一時停止)を組む部品。位置は数で置く(容器を使わない: 置いたその場でフォーカスの移り先が決まる)。
# フォーカスの移動・決定・戻るは Godot の ui_up / ui_down / ui_left / ui_right / ui_accept / ui_cancel(パッドの A・B は main が足す)。
extends RefCounted

const W := 1280.0
const H := 720.0
const C_BG := Color("#1B1820")
const C_PANEL := Color("#2B2733")
const C_TEXT := Color("#F2EDE4")
const C_DIM := Color("#A99F95")
const C_ACCENT := Color("#F4B63C")
const C_BAD := Color("#FF6B5B")


static func label(text: String, size: int, color: Color = C_TEXT, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(text: String, size: int = 28) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", size)
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color(C_ACCENT, 0.25)
	focus.border_color = C_ACCENT
	focus.set_border_width_all(4)
	focus.set_corner_radius_all(6)
	b.add_theme_stylebox_override("focus", focus)
	return b


static func place(c: Control, x: float, y: float, w: float, h: float) -> Control:
	c.position = Vector2(x, y)
	c.size = Vector2(w, h)
	return c


## 画面いっぱいの地(下の画面の操作を止める)。
static func backdrop(parent: Control, color: Color = C_BG) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	parent.add_child(place(r, 0, 0, W, H))
	return r


## 縦に並べたボタン(真ん中ぞろえ)。返す物: ボタンの列。
static func column(parent: Control, items: Array, x: float, y: float, w: float, h: float, gap: float, size: int = 28) -> Array[Button]:
	var out: Array[Button] = []
	for i in items.size():
		var b := button(str(items[i]), size)
		parent.add_child(place(b, x, y + i * (h + gap), w, h))
		out.append(b)
	return out
