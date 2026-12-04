# 文言。画面に出す文字はここだけに置く(INV-7)。
# 写し元: knock-chain の core/strings.gd(コミット 242bcba)。
extends RefCounted

const TITLE := "RubbleRoute"
const SUBTITLE := "地形破壊横スクロール(仮称)"
const PHASE0_NOTE := "Phase 0 の試作: 絵とマス目の通り道を確かめる画面です。まだ遊べません"
const TILE_NOTE := "床のマス(仮の色)は 1 マスずつ ひび → 消える → 戻る を繰り返します"
const ANIM_LABELS := {"idle": "待機", "run": "走る", "smash": "叩く"}
const LEFT_SUFFIX := "(左向き)"
const SHEET_MISSING := "assets/sprites/player.json を読めない"
