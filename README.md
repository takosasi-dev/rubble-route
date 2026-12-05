# RubbleRoute(仮称)

> **開発の状況: Phase 1(遊びの芯)。名前は仮称。**
> 最初の面 1-1 の区間 1〜4(土を壊して進む → 支えを壊すと塊が揺れてから落ちる → 落ちた塊で敵を潰す → 石は溜め叩きで壊す)を通しで遊べます。絵は自分以外まだ仮の色と図形、音も仮です。

壁も床もマス目でできていて、ハンマーで壊せる横スクロールのアクションゲーム。支えを失った塊は揺れてから崩れ落ち、下の敵を潰す。壊して道・近道・隠し部屋を作りながら出口を目指す。Windows 用。絵は Blender の台本で作る。

![Blender の台本で描いた自分の 3 つの動き(上から 待機・走る・叩く)](docs/phase0-player.png)

![台本で 1 マスの板を割って描いた破片(上が れんが、下が 土)](docs/phase0-debris.png)

## 操作

| 動作 | キーボード | ゲームパッド |
|---|---|---|
| 歩く | A / D | 左スティック・十字キー |
| 狙う(上・下) | W / S を押しながら叩く | 左スティック・十字キーの上下 |
| 跳ぶ(押す長さで高さが変わる) | Space | A |
| 叩く(離した時に叩く。長く押してから離すと溜め叩き) | J | X |
| 最初からやり直す(長押し) | R | Back |

- 叩くは向きの 1 マスに傷 1。前を叩く時は、体の上の段から見て最初に詰まっているマス。溜め叩きは向きの先の 3 × 3 に傷 2 で、石も壊れる。
- 材料: 土(1 回)・れんが(2 回)・石(溜め叩きだけ)・ガラス(1 回)・金属と岩盤(壊れない)。
- 金属か岩盤につながっていない塊は、揺れてから真下へ落ちる。下にいる敵は潰れ、自分に当たると体力 −1。
- 起動引数: `--shake=0`(画面を揺らさない)・`--shake=0.5`・`--flash=0`(白い光を出さない)。例: `RubbleRoute.exe -- --shake=0 --flash=0`

## 動かすのに要る物

| 物 | 版 |
|---|---|
| Godot | 4.7.2(Windows の書き出しテンプレートも) |
| Blender | 4.2 LTS(絵を作り直す時だけ) |
| Python | 3.11 以上(効果音を作り直す時は標準ライブラリだけ。絵をシートにまとめる時は Pillow も) |

Godot と Blender の場所は環境変数 `GODOT`・`BLENDER` で渡します(無ければ PATH の `godot`・`blender`)。どのコマンドも窓を出しません。

```
python tools/gd.py import     # 最初に 1 回(取り込み)
python tools/gd.py test       # テスト(slow_fuzz は名前を渡した時だけ: python tools/gd.py test slow_fuzz)
python tools/gd.py run res://tools/api_probe.gd   # 使う API 名がこの版の Godot にあるか(API_OK)
python tools/gd.py run res://tests/make_replay.gd # bot に 1-1 を遊ばせ、入力の記録 data/replays/1-1.json を作り直す
python tools/gd.py export     # build/RubbleRoute.exe を作る
python tools/gd.py smoke      # 書き出した exe を窓なしで起動し、記録を流して 1-1 を通す(SMOKE_OK)
python tools/gd.py art        # Blender で描き出し(art_out/)、シートにまとめる(assets/sprites/)
python tools/gen_sfx.py       # 仮の効果音を合成する(assets/sfx/。何度回しても同じバイト列)
```

## 作り

```
core/        画面に依存しないロジック。world.gd(1 面と step)・grid.gd(マス目)・support.gd(支え)・chunks.gd(揺れる・落ちる塊)・
             player.gd・enemy_kinds.gd・stage_store.gd(面の読み込み)・reach_check.gd(出口に届くか)・rng.gd・balance.gd・strings.gd
ui/          画面。core の snapshot と events を描くだけ(main・stage_view・chunk_view・field_view・debris・fx・actor・sprites・kit)
audio/       効果音の再生
data/        面(stages/<区域>/<番号>.json と地形の png。1 px = 1 マス、色 = 材料)と入力の記録(replays/)
art_src/     Blender の台本(player.py・debris.py)と色の表(palette.py)
tools/       gd.py(窓なしで回す入口)・art/(描き出しとシート)・gen_sfx.py・api_probe.gd
tests/       自前のテストランナー・bot・でたらめに壊す試験(fuzz)
```

core は 1 tick = 1/120 秒で進み、同じ面と同じ入力なら毎回同じ結果になります(乱数も種つきの自前の物だけ)。マス目の正は core/grid.gd だけで、画面の TileMapLayer は events を写すだけです。

絵は「台本で形と骨と動きを組む → 背景透過の連番を描き出す → 1 枚のシートとコマの表(足元の点・印)にまとめる → Godot が起動時に読む」の流れです。2 倍の大きさで描き、画面では半分に縮めて出します。縮尺は 1 マス = 1 m = 画面の 40 px。破片は、1 マスの板を種を固定した点でボロノイの形に割って描きます。

## ライセンス

MIT(LICENSE)。
