# 調整値。数値はここだけに置く(INV-7)。Phase 0 では刻み・1 フレームの上限・マスの大きさと、試作の画面の値だけ。
# 仕様書 §9.11 の残りの値は Phase 1 で足し、測って決めて §8.2 に書く。
# 写し元: knock-chain の core/balance.gd(コミット 242bcba)。
extends RefCounted

const TICK_HZ := 120
const MAX_STEPS_PER_FRAME := 8
const SMOKE_SECONDS := 1.0  # --smoke で画面を出してから終わるまで
const TILE_PX := 40  # 1 マス = 1 m = 40 px(絵の縮尺 render.py の PX_PER_M 80 の半分)
const DEMO_TILE_SECONDS := 0.2  # Phase 0 の画面で床のマスを 1 つ書き換える間隔
