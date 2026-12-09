"""BGM 4 曲(区域 1〜4 に 1 曲ずつ)を合成して assets/bgm/area<N>.wav に書く。標準ライブラリだけ・乱数は種を固定(何度回しても同じバイト列)。
16bit PCM・モノラル・22050 Hz。曲は 1 周ぴったりで、頭は 0 から立ち上がり、尻は 0 へ下りる(繰り返しの継ぎ目で切れない。tests/test_bgm.gd が見る)。
WAV は git に入れない(.gitignore)。tools/gd.py が test・export の前に、無ければ作る。写し元: parry-duel の tools/gen_bgm.py(コミット df8197f)の
hz・table・fade の形を写し、ogg への変換・試聴ページ・音量合わせを外して、曲はこのゲームの物にした。

    python tools/gen_bgm.py            4 曲を書く
    python tools/gen_bgm.py --check    作り直した物が今のファイルと同じバイト列か見る(違えば終了コード 1)
"""

import math
import random
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "bgm"
RATE = 22050
TAU = 2 * math.pi
SIZE = 2048  # 波形表の長さ
PEAK = 0.7  # 最大振幅(−3 dBFS)。曲の大きさは balance.gd の BGM_DB で下げる
HEAD_FADE = 0.004  # 頭の立ち上がり(秒)
TAIL_FADE = 0.05  # 尻の下り(秒)


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


_tables = {}


def table(amps):
    """1 周期の波形(amps[k-1] が k 倍音の大きさ)。補間のために頭の 1 点を尻に足しておく。"""
    if amps not in _tables:
        t = [sum(a * math.sin(TAU * k * j / SIZE) for k, a in enumerate(amps, 1)) for j in range(SIZE)]
        peak = max(abs(v) for v in t)
        t = [v / peak for v in t]
        _tables[amps] = t + t[:1]
    return _tables[amps]


# 音色(倍音の大きさ)
PLUCK = (1.0, 0.5, 0.3, 0.2, 0.12, 0.08)
BELL = (1.0, 0.0, 0.0, 0.45, 0.0, 0.0, 0.25, 0.0, 0.0, 0.0, 0.12)
SOFT = (1.0, 0.25, 0.08)
SQUARE = (1.0, 0.0, 0.33, 0.0, 0.2, 0.0, 0.14, 0.0, 0.11)
SAW = (1.0, 0.5, 0.33, 0.25, 0.2, 0.17, 0.14, 0.12)


def note(buf, at, dur, m, amps, gain, attack=0.005, decay=0.0, release=0.04, detune=0.0):
    """音を 1 つ buf に足す。dur 秒の中で立ち上がり・exp(-decay t) で減り・最後の release 秒で 0 へ下りる(dur を越えて鳴らさない)。
    1 周の終わりを越える分は切る(尻で 0 に下りるように release を掛け直す)。"""
    start = int(at * RATE)
    n = min(int(dur * RATE), len(buf) - start)
    if n <= 0:
        return
    tab = table(amps)
    inc = SIZE * hz(m) * 2 ** (detune / 1200) / RATE
    a = max(1, int(attack * RATE))
    r = max(1, min(int(release * RATE), n))
    p = 0.0
    for i in range(n):
        j = int(p)
        v = tab[j] + (tab[j + 1] - tab[j]) * (p - j)
        e = gain
        if decay:
            e *= math.exp(-decay * i / RATE)
        if i < a:
            e *= i / a
        if i >= n - r:
            e *= (n - 1 - i) / r
        buf[start + i] += v * e
        p += inc
        if p >= SIZE:
            p -= SIZE


def kick(buf, at, gain):
    start = int(at * RATE)
    n = min(int(0.22 * RATE), len(buf) - start)
    ph = 0.0
    for i in range(n):
        t = i / RATE
        f = 45 + 90 * math.exp(-t * 30)
        buf[start + i] += gain * math.sin(ph) * math.exp(-t * 14) * min(1.0, (n - 1 - i) / 60)
        ph += TAU * f / RATE


def noise(buf, at, dur, gain, decay, rng, bright):
    """ノイズの粒(bright が大きいほど高い所だけ)。打楽器の頭・ハイハット・スネアの皮。"""
    start = int(at * RATE)
    n = min(int(dur * RATE), len(buf) - start)
    prev = 0.0
    for i in range(n):
        x = rng.random() * 2 - 1
        y = x - prev * bright  # 1 次の差分で低い所を削る
        prev = x
        buf[start + i] += gain * y * math.exp(-decay * i / RATE) * min(1.0, (n - 1 - i) / 40)


def echo(buf, sec, feedback, wet):
    """1 本のやまびこ(繰り返し 1 周の中だけ。尻から頭へは回さない)。"""
    d = int(sec * RATE)
    out = buf[:]
    for i in range(d, len(buf)):
        out[i] += out[i - d] * feedback
    return [a + (b - a) * wet for a, b in zip(buf, out)]


def lowpass(buf, fc):
    a = 1 - math.exp(-TAU * fc / RATE)
    y = 0.0
    out = []
    for v in buf:
        y += a * (v - y)
        out.append(y)
    return out


# ---- 曲 ---------------------------------------------------------------------------------------------
# 区域ごとに雰囲気を変える: 1 土の坑道(軽い・はずむ)/ 2 れんがの遺跡(謎めいた・鐘)/ 3 石の洞窟(遅い・低い・しずく)/ 4 鉄の工場(速い・刻む・金物)
# chords は 2 小節ごとの和音(根の半音の数, 長 = True / 短 = False)。scale は旋律に使う音(根からの半音)。drums は 1 小節 16 の刻み(K 太鼓・S 小太鼓・h 刻み・. 休み)。

SONGS = {
    "area1": {"seed": 11, "bpm": 112, "bars": 16, "root": 57, "scale": (0, 3, 5, 7, 10),
              "chords": [(0, False), (5, False), (-2, True), (-5, True)], "lead": PLUCK, "bass": SOFT, "pad": SOFT,
              "drums": ["K.h.S.h.K.hKS.h.", "K.h.S.h.K.h.S.hh"], "lead_gain": 0.32, "bass_gain": 0.5, "pad_gain": 0.07,
              "rhythm": (1, 0, 1, 1, 0, 1, 0, 1), "bass_rhythm": (1, 0, 0, 1, 0, 0, 1, 0), "echo": (0.27, 0.3, 0.25), "cut": 4500},
    "area2": {"seed": 22, "bpm": 96, "bars": 16, "root": 50, "scale": (0, 2, 3, 5, 7, 9, 10),
              "chords": [(0, False), (-2, True), (3, True), (-5, True)], "lead": BELL, "bass": PLUCK, "pad": SAW,
              "drums": ["K...h...S...h..K", "K...h.h.S...h.S."], "lead_gain": 0.26, "bass_gain": 0.45, "pad_gain": 0.05,
              "rhythm": (1, 0, 0, 1, 0, 0, 1, 0), "bass_rhythm": (1, 0, 0, 0, 1, 0, 1, 0), "echo": (0.31, 0.4, 0.35), "cut": 3800},
    "area3": {"seed": 33, "bpm": 80, "bars": 12, "root": 52, "scale": (0, 1, 3, 5, 7, 8, 10),
              "chords": [(0, False), (1, True), (0, False), (-2, True)], "lead": BELL, "bass": SOFT, "pad": SOFT,
              "drums": ["K.......K...S...", "K.......K..K..S."], "lead_gain": 0.22, "bass_gain": 0.55, "pad_gain": 0.09,
              "rhythm": (1, 0, 0, 0, 0, 1, 0, 0), "bass_rhythm": (1, 0, 0, 0, 0, 0, 0, 0), "echo": (0.56, 0.45, 0.45), "cut": 2600},
    "area4": {"seed": 44, "bpm": 132, "bars": 16, "root": 48, "scale": (0, 2, 3, 5, 7, 8, 11),
              "chords": [(0, False), (-4, True), (-2, True), (-5, True)], "lead": SQUARE, "bass": SAW, "pad": SQUARE,
              "drums": ["K.hhS.hhK.hhS.hK", "K.hhS.hhKKhhS.hh"], "lead_gain": 0.2, "bass_gain": 0.33, "pad_gain": 0.035,
              "rhythm": (1, 1, 0, 1, 1, 0, 1, 0), "bass_rhythm": (1, 1, 1, 1, 1, 1, 1, 1), "echo": (0.23, 0.25, 0.2), "cut": 5000},
}


def compose(s):
    """1 曲の 1 周(list[float])。和音を 2 小節ずつ・旋律は種の乱数で音階を歩く・低音と太鼓は決まった刻み。"""
    rng = random.Random(s["seed"])
    beat = 60.0 / s["bpm"]
    bar = beat * 4
    total = bar * s["bars"]
    buf = [0.0] * int(total * RATE)
    root = s["root"]
    scale = s["scale"]
    deg = 0
    for b in range(s["bars"]):
        ch, major = s["chords"][(b // 2) % len(s["chords"])]
        third = 4 if major else 3
        t0 = b * bar
        # 和音の伸ばし(小節ごとに立ち上げ直す。3 本を少しずらしてうならせる)
        for k, iv in enumerate((0, third, 7)):
            note(buf, t0, bar, root + 12 + ch + iv, s["pad"], s["pad_gain"], attack=0.25, release=0.3, detune=(-6, 0, 5)[k])
        # 低音(8 分の刻み)
        for k, on in enumerate(s["bass_rhythm"]):
            if on:
                m = root - 12 + ch + (7 if k in (3, 6) and s["bpm"] < 120 else 0)
                note(buf, t0 + k * beat / 2, beat / 2, m, s["bass"], s["bass_gain"], attack=0.004, decay=3.0, release=0.03)
        # 旋律(8 分の刻みの決まった並び。音は音階を 1〜2 段ずつ歩く。強い拍は和音の音に寄せる)
        for k, on in enumerate(s["rhythm"]):
            if not on or (b % 4 == 3 and k >= 4):  # 4 小節目の後半は休む(句読点)
                continue
            deg = max(-2, min(len(scale) + 3, deg + rng.choice((-2, -1, -1, 1, 1, 2))))
            octave, idx = divmod(deg, len(scale))
            m = root + 12 + ch * 0 + scale[idx] + 12 * octave
            if k % 4 == 0:  # 強い拍: 和音の根か 5 度へ
                m = root + 12 + ch + rng.choice((0, 7, 12))
            length = beat / 2 * (2 if k + 1 < len(s["rhythm"]) and not s["rhythm"][k + 1] else 1)
            note(buf, t0 + k * beat / 2, length, m, s["lead"], s["lead_gain"], attack=0.006, decay=2.2, release=0.05)
        # 太鼓
        pat = s["drums"][b % len(s["drums"])]
        for k, c in enumerate(pat):
            at = t0 + k * beat / 4
            if c == "K":
                kick(buf, at, 0.6)
            elif c == "S":
                noise(buf, at, 0.16, 0.25, 22, rng, 0.3)
                note(buf, at, 0.08, 62, SOFT, 0.12, attack=0.001, decay=30)
            elif c == "h":
                noise(buf, at, 0.04, 0.08, 70, rng, 0.95)
    d, fb, wet = s["echo"]
    buf = echo(buf, d, fb, wet)
    return lowpass(buf, s["cut"])


def finish(buf):
    """頭 HEAD_FADE 秒で 0 から上げ、尻 TAIL_FADE 秒で 0 へ下ろし、最大振幅を PEAK にして 16bit にする。"""
    n = len(buf)
    a, r = int(HEAD_FADE * RATE), int(TAIL_FADE * RATE)
    for i in range(a):
        buf[i] *= i / a
    for i in range(r):
        buf[n - 1 - i] *= i / r
    k = PEAK * 32767 / max(abs(v) for v in buf)
    return struct.pack("<%dh" % n, *(round(v * k) for v in buf))


def wav_bytes(data):
    """16bit モノラルの WAV(RIFF の fmt と data だけ)。"""
    fmt = struct.pack("<HHIIHH", 1, 1, RATE, RATE * 2, 2, 16)
    body = b"WAVE" + b"fmt " + struct.pack("<I", len(fmt)) + fmt + b"data" + struct.pack("<I", len(data)) + data
    return b"RIFF" + struct.pack("<I", len(body)) + body


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    check = "--check" in sys.argv
    OUT.mkdir(parents=True, exist_ok=True)
    bad = 0
    for name, s in SONGS.items():
        data = wav_bytes(finish(compose(s)))
        path = OUT / (name + ".wav")
        if check:
            same = path.exists() and path.read_bytes() == data
            bad += 0 if same else 1
            print("%s %s" % (name, "同じ" if same else "違う"))
        else:
            path.write_bytes(data)
            print("%s %.1f 秒 %d バイト" % (name, (len(data) - 44) / 2 / RATE, len(data)))
    if check:
        print("BGM_SAME" if bad == 0 else "BGM_DIFF")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
