# RubbleRoute(仮称)

> **開発の状況: Phase 0、まだ遊べない、名前は仮称。**
> いまあるのは、Godot のプロジェクト・Windows の exe の書き出し・テスト・Blender で描いた自分(待機・走る・叩く)と破片(土・れんが)をシートにして Godot で読む通り道と、TileMapLayer のマスを 1 つずつ書き換える試しだけです。

壁も床もマス目でできていて、ハンマーで壊せる横スクロールのアクションゲーム。支えを失った塊は揺れてから崩れ落ち、下の敵を潰す。壊して道・近道・隠し部屋を作りながら出口を目指す。Windows 用。絵は Blender の台本で作る。

![Blender の台本で描いた自分の 3 つの動き(上から 待機・走る・叩く)](docs/phase0-player.png)

![台本で 1 マスの板を割って描いた破片(上が れんが、下が 土)](docs/phase0-debris.png)

## 動かすのに要る物

| 物 | 版 |
|---|---|
| Godot | 4.7.2(Windows の書き出しテンプレートも) |
| Blender | 4.2 LTS(絵を作り直す時だけ) |
| Python | 3.11 以上と Pillow(絵をシートにまとめる時だけ) |

Godot と Blender の場所は環境変数 `GODOT`・`BLENDER` で渡します(無ければ PATH の `godot`・`blender`)。どのコマンドも窓を出しません。

```
python tools/gd.py import     # 最初に 1 回(取り込み)
python tools/gd.py test       # テスト
python tools/gd.py run res://tools/api_probe.gd   # 使う API 名がこの版の Godot にあるか(API_OK)
python tools/gd.py export     # build/RubbleRoute.exe を作る
python tools/gd.py smoke      # 書き出した exe を窓なしで 1 秒動かし、終了コード 0 を確かめる
python tools/gd.py art        # Blender で描き出し(art_out/)、シートにまとめる(assets/sprites/)
```

## 作り

```
core/        画面に依存しないロジック(乱数・調整値・文言)
ui/          画面。シートの読み込み(sprites.gd)・足元で立たせる絵(actor.gd)・マス目の絵(stage_view.gd、TileMapLayer)
art_src/     Blender の台本(player.py・debris.py)と色の表(palette.py)
tools/art/   render.py(Blender で描き出す)・pack.py(シートと表にまとめる)
assets/sprites/  シートの PNG とコマの表の JSON
tests/       自前のテストランナー(python tools/gd.py test)
```

絵は「台本で形と骨と動きを組む → 背景透過の連番を描き出す → 1 枚のシートとコマの表(足元の点・印)にまとめる → Godot が起動時に読む」の流れです。2 倍の大きさで描き、画面では半分に縮めて出します。縮尺は 1 マス = 1 m = 画面の 40 px。

破片は、1 マスの板を種を固定した点でボロノイの形に割り(`bmesh` の平面で切る)、かけらを少し傾けて 1 コマに 1 つずつ描きます。同じ台本からは同じ絵が出ます。

## ライセンス

MIT(LICENSE)。
