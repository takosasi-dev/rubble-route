# 画面の色の表。art_src/palette.py の PALETTE と同じ値を持つ(共通 §5.2。tests/test_art.gd が食い違いを見る)。
# 写し元: knock-chain の ui/kit.gd(コミット 242bcba)。色と項目はこのゲームの物。
extends RefCounted

const PALETTE := {
	"skin": "#F2C29B",
	"helmet": "#F4B63C",
	"shirt": "#2F8F86",
	"pants": "#3B4A6B",
	"glove": "#E0703A",
	"shoe": "#2A2530",
	"handle": "#9A6A3C",
	"hammer": "#7E8A99",
	"line": "#1A1420",
	"eye": "#1A1420",
	"dirt": "#9B6B43",
	"brick": "#B84A3A",
	"stone": "#8C8A86",
	"glass": "#9FD8E8",
	"metal": "#A9B4C0",
	"bedrock": "#2B2733",
	"walker": "#7A4FA0",
	"exit": "#F4D35E",
}


static func color(key: String) -> Color:
	return Color(PALETTE[key])
