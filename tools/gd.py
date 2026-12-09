"""Godot と Blender を窓なしで回す入口(取り込み・テスト・書き出し・exe の smoke・絵の描き出し)。
Godot の場所は環境変数 GODOT、Blender は BLENDER(無ければ PATH の godot / blender)。user:// は build/appdata に分ける。
BGM の WAV(git に入れない)は、test・export・run の前に無ければ tools/gen_bgm.py で作り、Godot に取り込ませる。
写し元: knock-chain の tools/gd.py(コミット 242bcba)。

    python tools/gd.py import
    python tools/gd.py test [test_core ...]
    python tools/gd.py export          build/RubbleRoute.exe を作る
    python tools/gd.py smoke           書き出した exe を --headless --smoke で起動し、終了コード 0 と SMOKE_OK を見る
    python tools/gd.py art [<物> ...]  Blender で描き出し(art_out/)、シートにまとめる(assets/sprites/)
    python tools/gd.py run res://tools/<スクリプト>.gd [引数 ...]
"""

import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("GODOT", "godot")
BLENDER = os.environ.get("BLENDER", "blender")
EXE = ROOT / "build" / "RubbleRoute.exe"
FLAGS = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def _env() -> dict:
    env = dict(os.environ)
    appdata = ROOT / "build" / "appdata"  # user:// を手元の本物と分ける
    appdata.mkdir(parents=True, exist_ok=True)
    (ROOT / "build" / ".gdignore").touch()
    env["APPDATA"] = str(appdata)
    return env


def _run(cmd: list[str], timeout: int, need: bytes = b"") -> int:
    try:
        done = subprocess.run(cmd, env=_env(), timeout=timeout, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              creationflags=FLAGS, cwd=ROOT)
    except subprocess.TimeoutExpired as e:
        sys.stdout.buffer.write(e.stdout or b"")
        print(f"\n{timeout} 秒で終わらなかった")
        return 124
    sys.stdout.buffer.write(done.stdout)
    sys.stdout.flush()
    # テストが呼んだ先のスクリプトエラーは、ランナーからは見えない(その関数が黙って止まる)。出力で拾って失敗にする
    if b"SCRIPT ERROR" in done.stdout and done.returncode == 0:
        print("出力に SCRIPT ERROR がある")
        return 1
    if need and need not in done.stdout:
        print(f"出力に {need.decode()} が無い")
        return 1
    return done.returncode


def godot(args: list[str], timeout: int = 600, need: bytes = b"") -> int:
    return _run([GODOT, "--headless", "--path", str(ROOT), *args], timeout, need)


BGM = [ROOT / "assets" / "bgm" / f"area{n}.wav" for n in range(1, 5)]


def ensure_bgm() -> int:
    """BGM の WAV が無ければ作り、取り込み(.import)が無ければ Godot に取り込ませる(--script は新しいファイルを取り込まない)。"""
    if not all(p.exists() for p in BGM):
        code = _run([sys.executable, str(ROOT / "tools" / "gen_bgm.py")], 600)
        if code != 0:
            return code
    if not all(Path(str(p) + ".import").exists() for p in BGM) or not (ROOT / ".godot" / "imported").exists():
        return godot(["--import"])
    return 0


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    cmd, rest = sys.argv[1], sys.argv[2:]
    if cmd in ("test", "export", "run"):
        code = ensure_bgm()
        if code != 0:
            return code
    if cmd == "import":
        return godot(["--import"])
    if cmd == "test":
        return godot(["--script", "res://tests/run_tests.gd", "--", *rest], timeout=900)
    if cmd == "export":
        EXE.parent.mkdir(parents=True, exist_ok=True)
        code = godot(["--export-release", "Windows Desktop", str(EXE.relative_to(ROOT).as_posix())])
        if code == 0 and not EXE.exists():
            print(f"{EXE} ができていない")
            return 1
        if code == 0:
            print(f"EXPORT_OK {EXE.name} {EXE.stat().st_size} バイト")
        return code
    if cmd == "smoke":  # 窓も音も出さない(--headless)。1 秒後に終了コード 0
        if not EXE.exists():
            print("先に python tools/gd.py export")
            return 1
        return _run([str(EXE), "--headless", "--", "--smoke"], 120, need=b"SMOKE_OK")
    if cmd == "art":
        out = ROOT / "art_out"
        code = _run([BLENDER, "--background", "--factory-startup", "--python", str(ROOT / "tools" / "art" / "render.py"),
                     "--", str(out), *rest], 3600, need=b"RENDER_OK")
        if code != 0:
            return code
        return _run([sys.executable, str(ROOT / "tools" / "art" / "pack.py"), str(out), str(ROOT / "assets" / "sprites")], 600)
    if cmd == "run" and rest:
        return godot(["--script", rest[0], "--", *rest[1:]])
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
