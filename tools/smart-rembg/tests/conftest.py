import json
import os
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
CLI = str(ROOT / "smart-rembg")
FIX = ROOT / "tests" / "fixtures"
OUT = ROOT / "out"
PHOTO = Path(os.environ.get("SMART_REMBG_TEST_PHOTO", FIX / "headphones_src.jpg"))


def run_cli(*args, env=None, timeout=900):
    r = subprocess.run([CLI, *map(str, args)], capture_output=True, text=True, timeout=timeout,
                       env={**os.environ, **(env or {})})
    events = [json.loads(line) for line in r.stdout.splitlines() if line.strip()]
    return r.returncode, events, r.stderr


def ffprobe(path, *entries):
    r = subprocess.run(["ffprobe", "-v", "error", "-print_format", "json", "-show_streams", str(path)],
                       capture_output=True, text=True, check=True)
    return json.loads(r.stdout)["streams"]


@pytest.fixture(scope="session")
def cutout():
    OUT.mkdir(exist_ok=True)
    png = OUT / "test_cutout.png"
    code, ev, err = run_cli("photo", PHOTO, "-o", png)
    assert code == 0, err
    return png


@pytest.fixture(scope="session")
def clip(cutout):
    """3 s 1280x720 30 fps clip: the cut-out headphones sway over a moving gradient, with a 440 Hz AAC tone."""
    mp4 = OUT / "test_clip.mp4"
    flt = ("[1:v]scale=-2:520[o];[0:v][o]overlay=x='(W-w)/2+150*sin(2*PI*t/3)':y='(H-h)/2':format=auto,"
           "format=yuv420p[v]")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "gradients=size=1280x720:rate=30:duration=3",
                    "-loop", "1", "-framerate", "30", "-i", str(cutout), "-f", "lavfi", "-i",
                    "sine=frequency=440:sample_rate=44100:duration=3", "-filter_complex", flt, "-map", "[v]",
                    "-map", "2:a", "-t", "3", "-c:v", "libx264", "-crf", "16", "-c:a", "aac", "-b:a", "128k",
                    str(mp4)], check=True)
    return mp4
