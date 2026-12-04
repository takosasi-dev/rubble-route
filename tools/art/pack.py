# render.py の連番を、物ごとに 1 枚のシート(assets/sprites/<物>.png)とコマの表(<物>.json、共通 §5.3 の形)にまとめる。
# 写し元: knock-chain の tools/art/pack.py(コミット 242bcba)。
# 使い方: python tools/art/pack.py <render.py の出力> <assets/sprites>
# 検査: json のコマの数が連番の PNG の数と一致しなければ終了コード 1。不透明な所の平均の色を印字する(照りで色が寄っていないかを見る)。
import json
import sys
from pathlib import Path

from PIL import Image, ImageStat

SCALE = 0.5  # 2 倍で描いて画面では半分(共通 §5.2)


def avg_color(images):
    total, n = [0.0, 0.0, 0.0], 0
    for im in images:
        mask = im.getchannel("A").point(lambda a: 255 if a > 200 else 0)
        st = ImageStat.Stat(im.convert("RGB"), mask=mask)
        if st.count[0]:
            total = [t + m * st.count[0] for t, m in zip(total, st.mean)]
            n += st.count[0]
    return "#%02X%02X%02X" % tuple(round(v / max(n, 1)) for v in total)


def pack(thing: Path, out: Path) -> bool:
    meta = json.loads((thing / "meta.json").read_text(encoding="utf-8"))
    w, h = meta["size"]
    anims = meta["animations"]
    cols = max(len(a["frames"]) for a in anims.values())
    sheet = Image.new("RGBA", (cols * w, len(anims) * h), (0, 0, 0, 0))
    doc = {"version": 1, "name": meta["name"], "scale": SCALE, "animations": {}}
    ok = True
    all_images = []
    for row, (name, a) in enumerate(anims.items()):
        files = sorted((thing / name).glob("*.png"))
        if len(files) != len(a["frames"]):
            print(f"NG  {meta['name']}/{name}: 連番 {len(files)} 枚、表 {len(a['frames'])} コマ")
            ok = False
            continue
        frames = []
        for i, (f, fr) in enumerate(zip(files, a["frames"])):
            im = Image.open(f).convert("RGBA")
            sheet.alpha_composite(im, (i * w, row * h))
            all_images.append(im)
            frames.append({"x": i * w, "y": row * h, "w": w, "h": h, "pivot": fr["pivot"], "marks": fr["marks"]})
        doc["animations"][name] = {"fps": a["fps"], "loop": a["loop"], "frames": frames}
    out.mkdir(parents=True, exist_ok=True)
    sheet.save(out / f"{meta['name']}.png", optimize=True)
    (out / f"{meta['name']}.json").write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n", encoding="utf-8", newline="\n")
    counts = ", ".join(f"{k} {len(v['frames'])}" for k, v in doc["animations"].items())
    print(f"{'OK' if ok else 'NG'}  {meta['name']}: {sheet.size[0]}x{sheet.size[1]}、{counts}、平均の色 {avg_color(all_images)}")
    return ok


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    if len(sys.argv) != 3:
        print("使い方: python tools/art/pack.py <render.py の出力> <assets/sprites>")
        return 2
    src, out = Path(sys.argv[1]), Path(sys.argv[2])
    things = sorted(p for p in src.iterdir() if (p / "meta.json").exists())
    if not things:
        print(f"{src} に meta.json のある物が無い")
        return 1
    return 0 if all([pack(t, out) for t in things]) else 1


if __name__ == "__main__":
    sys.exit(main())
