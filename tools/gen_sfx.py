"""効果音 14 個(仮。Phase 1 の 8 個と Phase 2 の 6 個)を合成して assets/sfx/<名前>.wav に書く。標準ライブラリだけ・乱数は種を固定(何度回しても同じバイト列)。
16bit PCM・モノラル・44100 Hz。写し元: parry-duel の tools/gen_sfx.py(コミット df8197f)の部品(tone・hiss・norm・drive・wobble・mix・burst・
lowpass・reverb・thump・_metal・finish)をそのまま写し、音の作り方(hit 以下)はこのゲームの物にした。
    python tools/gen_sfx.py
"""

import math
import random
import struct
import wave
from pathlib import Path

OUT = Path(__file__).resolve().parents[1] / "assets" / "sfx"
RATE = 44100
TAU = 2 * math.pi
RELEASE = int(0.003 * RATE)  # 部品の尻を切る時の短い下り
HEAD_FADE = int(0.0005 * RATE)  # ファイルの頭。打つ音の立ち上がりを 1 ms 以内に保つ
TAIL_FADE = int(0.006 * RATE)  # ファイルの尻


def silence(dur):
    return [0.0] * int(dur * RATE)


def tone(buf, at, dur, f0, f1=None, gain=1.0, decay=0.0, attack=0.0, bend=1.0):
    """正弦波 1 本を buf に足す。f0→f1 へ指数で滑り(bend が 1 より小さいと前半で大きく動く)、exp(-decay*t) で消える。"""
    f1 = f1 or f0
    start = int(at * RATE)
    n = min(int(dur * RATE), len(buf) - start)
    phase = 0.0
    for i in range(n):
        t = i / RATE
        e = gain * math.exp(-decay * t) * min(1.0, (n - i) / RELEASE)
        if t < attack:
            e *= t / attack
        buf[start + i] += e * math.sin(phase)
        phase += TAU * f0 * (f1 / f0) ** ((i / n) ** bend) / RATE


def hiss(rng, buf, at, dur, f0, f1, q, gain=1.0, decay=0.0, attack=0.0, swell=0.0, mode=1):
    """帯域を f0→f1 へ動かしたノイズを buf に足す(状態変数フィルター)。mode: 0 低域・1 帯域・2 高域。
    swell を入れると音量が山なりになる(小さいほど山が前に寄る)。入れなければ exp(-decay*t)。"""
    start = int(at * RATE)
    n = min(int(dur * RATE), len(buf) - start)
    low = band = 0.0
    for i in range(n):
        x = i / n
        t = i / RATE
        f = 2 * math.sin(math.pi * min(f0 * (f1 / f0) ** x, 7000.0) / RATE)
        damp = min(1.0 / q, 2.0 / f - 0.5 * f - 0.05)  # これを超えるとフィルターが発散する
        high = rng.random() * 2 - 1 - low - damp * band
        band += f * high
        low += f * band
        if swell:
            e = math.sin(math.pi * x ** swell)
        else:
            e = math.exp(-decay * t) * min(1.0, (n - i) / RELEASE)
        if t < attack:
            e *= t / attack
        buf[start + i] += gain * e * (low, band, high)[mode]


def norm(buf):
    """最大振幅を 1 にそろえる。部品を重ねる時の gain を、聞こえる大きさの比として書けるようにする。"""
    peak = max(abs(s) for s in buf)
    for i in range(len(buf)):
        buf[i] /= peak
    return buf


def drive(buf, amount):
    """tanh でつぶして倍音を足す。低い音が小さいスピーカーでも聞こえるようにする。"""
    for i in range(len(buf)):
        buf[i] = math.tanh(buf[i] * amount)
    return buf


def wobble(buf, r0, r1, depth):
    """音量を r0→r1 Hz で揺らす(きしみ)。"""
    n = len(buf)
    phase = 0.0
    for i in range(n):
        buf[i] *= 1 - depth * (0.5 + 0.5 * math.sin(phase)) ** 2
        phase += TAU * r0 * (r1 / r0) ** (i / n) / RATE
    return buf


def mix(dst, src, at=0.0, gain=1.0):
    start = int(at * RATE)
    for i in range(min(len(src), len(dst) - start)):
        dst[start + i] += src[i] * gain


def burst(seed, dur, f0, f1, q, decay, mode=1):
    """打撃の頭に置く、短いノイズ。"""
    buf = silence(dur)
    hiss(random.Random(seed), buf, 0, dur, f0, f1, q, decay=decay, mode=mode)
    return norm(buf)


def lowpass(buf, fc, passes=2):
    """1 次の低域通過を passes 回。耳に刺さる高い所を丸める。"""
    a = 1 - math.exp(-TAU * fc / RATE)
    for _ in range(passes):
        y = 0.0
        for i in range(len(buf)):
            y += a * (buf[i] - y)
            buf[i] = y
    return buf


def reverb(buf, tail, size=0.7, damp=0.4, wet=0.2):
    """小さな部屋の響き(櫛形 4 本 + 全域通過 2 本。Freeverb の形)。尻に tail 秒を足し、そこで静かに消す。
    合成した音の「乾いた電子音っぽさ」を消すのが目的。wet は響きの最大振幅を、元の音の最大振幅の何倍にするか。"""
    n = len(buf) + int(tail * RATE)
    dry = buf + [0.0] * (n - len(buf))
    out = [0.0] * n
    for d in (1116, 1188, 1277, 1356):
        line = [0.0] * d
        idx = 0
        store = 0.0
        for i in range(n):
            y = line[idx]
            store = y * (1 - damp) + store * damp
            line[idx] = dry[i] + store * size
            idx = (idx + 1) % d
            out[i] += y
    for d in (556, 441):
        line = [0.0] * d
        idx = 0
        for i in range(n):
            b = line[idx]
            x = out[i]
            line[idx] = x + b * 0.5
            out[i] = b - x
            idx = (idx + 1) % d
    k = wet * max(abs(s) for s in dry) / max(abs(s) for s in out)
    m = len(buf)
    for i in range(n):
        fade = 1.0 if i < m else 0.5 + 0.5 * math.cos(math.pi * (i - m) / (n - m))
        out[i] = (dry[i] + out[i] * k) * fade
    return out


def thump(dur, f0, f1, decay, amount=2.2):
    """低い胴(f0→f1 へ落ちる正弦 + 2 倍音)をつぶして倍音を足す。小さいスピーカーでも重さが残る。"""
    body = silence(dur)
    tone(body, 0, dur, f0, f1, decay=decay, bend=0.45)
    tone(body, 0, dur * 0.6, f0 * 2, f1 * 2, gain=0.5, decay=decay * 1.5, bend=0.45)
    return drive(norm(body), amount)


def _metal(dur, f0, parts):
    """金属の棒・板の倍音(整数倍でない)。parts は (比, 大きさ, 消える速さ)。近い比を 2 本置くと、うなりで金属のざらつきが出る。"""
    buf = silence(dur)
    for ratio, gain, decay in parts:
        tone(buf, 0, dur, f0 * ratio, gain=gain, decay=decay)
    return norm(buf)

def hit():
    # 土やれんがに当たった「ゴッ」: 短い胴 + 土の擦れ
    out = silence(0.16)
    mix(out, thump(0.12, 150, 80, 30, 2.4), gain=0.9)
    mix(out, burst(11, 0.04, 1400, 700, 0.8, 90, mode=0), gain=0.6)
    lowpass(out, 4000)
    return reverb(out, 0.1, size=0.6, damp=0.5, wet=0.1)


def crumble():
    # マスが壊れる「ザラッ」: 割れる頭 + 粒 14 個
    rng = random.Random(21)
    out = silence(0.32)
    mix(out, burst(22, 0.02, 2200, 1100, 0.8, 160), gain=0.7)
    mix(out, thump(0.18, 110, 60, 18), gain=0.5)
    for _ in range(14):
        u = rng.random()
        dur = 0.012 + 0.025 * rng.random()
        fc = 600 * 4 ** rng.random()
        grain = silence(dur)
        hiss(rng, grain, 0, dur, fc, fc * 0.8, 4 + 4 * rng.random(), decay=3 / dur)
        mix(out, norm(grain), at=0.01 + 0.26 * u ** 1.5, gain=(0.7 - 0.45 * u) * (0.6 + 0.4 * rng.random()))
    lowpass(out, 5500)
    return reverb(out, 0.2, size=0.7, damp=0.45, wet=0.18)


def clank():
    # 金属・石を叩いて効かない「ガン」: 詰まった金属がすぐ消える
    out = silence(0.2)
    mix(out, _metal(0.2, 330, [(1.0, 1.0, 26), (1.47, 0.7, 32), (2.09, 0.45, 44), (2.56, 0.3, 60)]))
    mix(out, burst(31, 0.015, 1800, 900, 0.8, 200), gain=0.5)
    lowpass(out, 4500)
    return reverb(out, 0.12, size=0.6, damp=0.5, wet=0.12)


def warn():
    # 塊が揺れ始める「ゴゴゴ」: 低い唸り(きしみで揺らす)+ ひびの音
    out = silence(0.36)
    rumble = silence(0.36)
    hiss(random.Random(41), rumble, 0, 0.36, 260, 180, 1.2, swell=0.4, mode=0)
    mix(out, norm(wobble(rumble, 22, 30, 0.7)), gain=0.9)
    crack = silence(0.05)
    hiss(random.Random(42), crack, 0, 0.05, 3000, 1500, 2.0, decay=80)
    mix(out, norm(crack), gain=0.35)
    lowpass(out, 3000)
    return out


def land():
    # 塊が着地する「ドシャッ」: 重い胴 + 崩れ + 粒
    rng = random.Random(51)
    out = silence(0.6)
    mix(out, thump(0.5, 75, 36, 7, 2.6), gain=0.95)
    mix(out, burst(52, 0.03, 1500, 700, 0.8, 100), gain=0.7)
    rubble = silence(0.5)
    hiss(rng, rubble, 0, 0.5, 1200, 250, 0.8, decay=7, mode=0)
    mix(out, norm(rubble), gain=0.5)
    for _ in range(16):
        u = rng.random()
        dur = 0.015 + 0.03 * rng.random()
        fc = 400 * 4 ** rng.random()
        grain = silence(dur)
        hiss(rng, grain, 0, dur, fc, fc * 0.8, 4, decay=3 / dur)
        mix(out, norm(grain), at=0.02 + 0.4 * u ** 1.5, gain=0.5 - 0.3 * u)
    lowpass(out, 5000)
    return reverb(out, 0.35, size=0.78, damp=0.4, wet=0.24)


def crush():
    # 敵が潰れる「グシャ」: 鈍い胴 + 下がる鳴き
    out = silence(0.3)
    mix(out, thump(0.2, 130, 50, 16, 2.6), gain=0.8)
    mix(out, burst(61, 0.06, 1200, 400, 0.7, 50, mode=0), gain=0.7)
    tone(out, 0.01, 0.18, 620, 210, gain=0.35, decay=14, bend=0.6)
    lowpass(out, 4000)
    return reverb(out, 0.16, size=0.6, damp=0.5, wet=0.14)


def hurt():
    # 自分が当たった「ドスッ」(parry-duel の hurt と同じ作り)
    out = silence(0.22)
    mix(out, thump(0.2, 120, 55, 16, 2.6), gain=0.9)
    mix(out, burst(71, 0.05, 1400, 600, 0.8, 70, mode=0), gain=0.8)
    tone(out, 0, 0.06, 480, 300, gain=0.4, decay=45, bend=0.5)
    lowpass(out, 3500)
    return reverb(out, 0.16, size=0.6, damp=0.5, wet=0.12)


def charge():
    # 溜めが満ちた「キン」: 小さな金属の鳴り
    out = silence(0.18)
    mix(out, burst(81, 0.004, 3500, 3500, 1.0, 700), gain=0.3)
    for ratio, gain, decay in [(1.0, 1.0, 18), (2.76, 0.3, 30)]:
        tone(out, 0, 0.18, 1175 * ratio, gain=gain, decay=decay, attack=0.002)
    lowpass(out, 6000)
    return reverb(out, 0.1, size=0.6, damp=0.5, wet=0.15)


def explode():
    # 樽の爆発「ドカン」: 低い胴 + 広い噴き出し + 粒(Phase 2)
    rng = random.Random(91)
    out = silence(0.7)
    mix(out, thump(0.6, 70, 30, 6, 3.0), gain=0.9)
    blast = silence(0.6)
    hiss(rng, blast, 0, 0.6, 2500, 300, 0.7, decay=6, mode=0)
    mix(out, norm(blast), gain=0.8)
    mix(out, burst(92, 0.03, 3000, 1200, 0.7, 60), gain=0.6)
    lowpass(out, 5000)
    return reverb(out, 0.35, size=0.8, damp=0.4, wet=0.25)


def shot():
    # 砲台の弾「ポン」: 短い胴 + 空気の抜け(Phase 2)
    out = silence(0.16)
    mix(out, thump(0.1, 260, 140, 30, 1.8), gain=0.8)
    mix(out, burst(101, 0.05, 1800, 900, 1.2, 60), gain=0.4)
    lowpass(out, 4500)
    return reverb(out, 0.08, size=0.5, damp=0.5, wet=0.1)


def throw():
    # 樽を投げる「ヒュッ」: 上がる風切り(Phase 2)
    out = silence(0.22)
    hiss(random.Random(111), out, 0, 0.22, 500, 1800, 2.5, swell=0.6)
    lowpass(out, 5000)
    return out


def tell():
    # 予兆「ピピッ」: 撃つ・投げる前の短い 2 つの音(Phase 2)
    out = silence(0.2)
    for at in (0.0, 0.09):
        tone(out, at, 0.07, 1320, gain=0.8, decay=30, attack=0.002)
    lowpass(out, 6000)
    return out


def gem():
    # 宝石を拾う「キラン」: 上がる 2 音(Phase 2)
    out = silence(0.35)
    tone(out, 0, 0.3, 1568, gain=0.7, decay=10, attack=0.002)
    tone(out, 0.07, 0.28, 2093, gain=0.8, decay=10, attack=0.002)
    lowpass(out, 7000)
    return reverb(out, 0.2, size=0.6, damp=0.4, wet=0.2)


def checkpoint():
    # チェックポイント「ポロン」: 3 音の和音を順に(Phase 2)
    out = silence(0.5)
    for i, f in enumerate((523, 659, 784)):
        tone(out, i * 0.06, 0.4, f, gain=0.6, decay=6, attack=0.003)
    lowpass(out, 6000)
    return reverb(out, 0.25, size=0.7, damp=0.4, wet=0.2)


# (名前, 作り方, 最大振幅 dBFS)。着地が一番大きい(大きさの差は ui が音量で付ける)
SOUNDS = [
    ("hit", hit, -5), ("break", crumble, -4), ("clank", clank, -7), ("warn", warn, -6),
    ("land", land, -1.5), ("crush", crush, -3), ("hurt", hurt, -2), ("charge", charge, -11),
    ("explode", explode, -1.5), ("shot", shot, -8), ("throw", throw, -10), ("tell", tell, -12),
    ("gem", gem, -8), ("checkpoint", checkpoint, -8),
]


def finish(buf, peak_db):
    """頭と尻を短くフェードしてから、最大振幅を peak_db に合わせて 16bit にする。"""
    n = len(buf)
    faded = [s * min(1.0, i / HEAD_FADE, (n - 1 - i) / TAIL_FADE) for i, s in enumerate(buf)]
    scale = 10 ** (peak_db / 20) * 32767 / max(abs(s) for s in faded)
    return struct.pack("<%dh" % n, *(round(s * scale) for s in faded))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, make, peak_db in SOUNDS:
        data = finish(make(), peak_db)
        with wave.open(str(OUT / (name + ".wav")), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(data)
        print("%-7s %4d ms  %5.1f dBFS" % (name, len(data) * 500 // RATE, peak_db))


if __name__ == "__main__":
    main()
