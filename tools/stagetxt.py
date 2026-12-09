"""面を文字で組む道具: 文字の形 <-> 面の png と json(data/stages/<区域>/)。Pillow のある Python で回す。面のエディターではない(文字を手で書く)。
dump で今の面を文字にし、直して build で書き戻す。build は png の隣に importer="keep" の .png.import も書く(exe の pck にそのまま入れる)。

    python tools/stagetxt.py dump <面.json> <出力.txt>
    python tools/stagetxt.py build <入力.txt> <出力の json>        png は json の隣(名前は json と同じで .png)
    python tools/stagetxt.py put <面.txt> x,y,文字[,長さ] ...       文字の形のマスを書き換える(頭の ; の行は数えない。長さを付けると横に並べる)

文字: . 空 D 土 B れんが S 石 G ガラス M 金属 # 岩盤
物(マスは空): P スタート E 出口 c チェックポイント w walker W 動かない walker d digger b bat
  < turret(左へ撃つ。右が壁) > turret(右へ撃つ。左が壁) a armored o bomber x 樽 g 出ている宝石 z boss_1 y boss_2 v boss_3 u boss_4
埋まった宝石: 1 土 2 れんが 3 石 4 ガラス(宝石の番号は x、y の順に振る)
頭の行: ;id 1-1 / ;par 240 / ;safe 30 50(塊に当たっても体力が減らない列)/ ;refill 左 上 右 下(ボスの面の吊り岩を戻す範囲)
"""
import json
import sys
from pathlib import Path
from PIL import Image

MAT = {".": "ffffff", "D": "8b5a2b", "B": "c0392b", "S": "808080", "G": "7fdbff", "M": "c0c0c0", "#": "000000"}
RMAT = {v: k for k, v in MAT.items()}
GEM_MAT = {"1": "D", "2": "B", "3": "S", "4": "G"}
KIND = {"w": "walker", "W": "walker", "d": "digger", "b": "bat", "<": "turret", ">": "turret", "a": "armored", "o": "bomber",
        "z": "boss_1", "y": "boss_2", "v": "boss_3", "u": "boss_4"}
RKIND = {v: k for k, v in KIND.items() if k not in "W<>"}
KEEP = '[remap]\n\nimporter="keep"\n'


def dump(json_path: str, out: str) -> None:
    doc = json.loads(Path(json_path).read_text(encoding="utf-8"))
    im = Image.open(Path(json_path).parent / doc["terrain"]).convert("RGB")
    w, h = im.size
    rows = [[RMAT["%02x%02x%02x" % im.getpixel((x, y))] for x in range(w)] for y in range(h)]

    def put(c, ch):
        rows[c[1]][c[0]] = ch

    put(doc["player_start"], "P")
    put(doc["exit"], "E")
    for c in doc.get("checkpoints", []):
        put(c, "c")
    for e in doc.get("enemies", []):
        k = e["kind"]
        if k == "turret":
            ch = "<" if e["facing"] == -1 else ">"
        else:
            ch = "W" if k == "walker" and e.get("static") else RKIND[k]
        put(e["cell"], ch)
    for b in doc.get("barrels", []):
        put(b, "x")
    for g in doc.get("gems", []):
        if g.get("buried"):
            m = rows[g["cell"][1]][g["cell"][0]]
            put(g["cell"], {v: k for k, v in GEM_MAT.items()}[m])
        else:
            put(g["cell"], "g")
    head = [f";id {doc['id']}", f";par {doc['grade']['par_seconds']}"]
    for r in doc.get("chunk_safe_x", []):
        head.append(f";safe {r[0]} {r[1]}")
    for r in doc.get("refill", []):
        head.append(";refill " + " ".join(str(v) for v in r))
    Path(out).write_text("\n".join(head + ["".join(r) for r in rows]) + "\n", encoding="utf-8", newline="\n")


def build(txt: str, json_path: str) -> None:
    lines = Path(txt).read_text(encoding="utf-8").splitlines()
    head = [l for l in lines if l.startswith(";")]
    rows = [l for l in lines if l and not l.startswith(";")]
    w = len(rows[0])
    for i, r in enumerate(rows):
        if len(r) != w:
            sys.exit(f"{txt}: 行 {i} の長さ {len(r)} != {w}")
    meta = {"id": "?", "par": 240, "safe": [], "refill": []}
    for l in head:
        k, *v = l[1:].split()
        if k == "refill":
            meta["refill"].append([int(x) for x in v])
        elif k == "safe":
            meta["safe"].append([int(v[0]), int(v[1])])
        elif k == "par":
            meta["par"] = int(v[0])
        else:
            meta[k] = v[0]
    im = Image.new("RGB", (w, len(rows)))
    doc = {"version": 1, "id": meta["id"], "terrain": Path(json_path).stem + ".png", "player_start": None, "exit": None,
           "enemies": [], "barrels": [], "gems": [], "checkpoints": []}
    gems = []
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            m = ch if ch in MAT else GEM_MAT.get(ch, ".")
            im.putpixel((x, y), tuple(int(MAT[m][k:k + 2], 16) for k in (0, 2, 4)))
            c = [x, y]
            if ch == "P":
                doc["player_start"] = c
            elif ch == "E":
                doc["exit"] = c
            elif ch == "c":
                doc["checkpoints"].append(c)
            elif ch == "x":
                doc["barrels"].append(c)
            elif ch == "g":
                gems.append((x, y, False))
            elif ch in GEM_MAT:
                gems.append((x, y, True))
            elif ch in KIND:
                e = {"kind": KIND[ch], "cell": c}
                if ch == "W":
                    e["static"] = True
                if ch in "<>":
                    e["facing"] = -1 if ch == "<" else 1
                doc["enemies"].append(e)
            elif ch not in MAT:
                sys.exit(f"{txt}: 知らない文字 {ch!r} ({x}, {y})")
    for i, (x, y, buried) in enumerate(sorted(gems), start=1):
        g = {"id": i, "cell": [x, y]}
        if buried:
            g["buried"] = True
        doc["gems"].append(g)
    doc["checkpoints"].sort()
    if meta["safe"]:
        doc["chunk_safe_x"] = meta["safe"]
    if meta["refill"]:
        doc["refill"] = meta["refill"]
    doc["grade"] = {"par_seconds": meta["par"]}
    out = Path(json_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    png = out.with_suffix(".png")
    im.save(png, optimize=True)
    Path(str(png) + ".import").write_text(KEEP, encoding="utf-8", newline="\n")
    # 1 行に 1 つの物(差分を読みやすく)
    parts = []
    for k, v in doc.items():
        if isinstance(v, list) and v and isinstance(v[0], (dict, list)):
            inner = ",\n    ".join(json.dumps(x, ensure_ascii=False) for x in v)
            parts.append(f'  "{k}": [\n    {inner}\n  ]')
        else:
            parts.append(f'  "{k}": {json.dumps(v, ensure_ascii=False)}')
    out.write_text("{\n" + ",\n".join(parts) + "\n}\n", encoding="utf-8", newline="\n")
    print(f"{out.name}: {w} x {len(rows)}、敵 {len(doc['enemies'])}・樽 {len(doc['barrels'])}・宝石 {len(doc['gems'])}・旗 {len(doc['checkpoints'])}")


def put(txt: str, *cells: str) -> None:
    p = Path(txt)
    lines = p.read_text(encoding="utf-8").splitlines()
    head = [l for l in lines if l.startswith(";")]
    rows = [list(l) for l in lines if l and not l.startswith(";")]
    for arg in cells:
        parts = arg.split(",")
        x, y, ch = int(parts[0]), int(parts[1]), parts[2]
        for i in range(int(parts[3]) if len(parts) > 3 else 1):
            rows[y][x + i] = ch
    p.write_text("\n".join(head + ["".join(r) for r in rows]) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    if len(sys.argv) < 3 or sys.argv[1] not in ("dump", "build", "put"):
        sys.exit(__doc__)
    {"dump": dump, "build": build, "put": put}[sys.argv[1]](*sys.argv[2:])
