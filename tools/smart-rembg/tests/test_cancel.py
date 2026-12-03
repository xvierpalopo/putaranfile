"""SIGINT/SIGTERM mid-video: exit 130, `cancelled` event, no leftover python/ffmpeg, no partial files."""
import json
import signal
import subprocess
import time

import pytest

from conftest import CLI, OUT


def _alive(marker):
    return subprocess.run(["pgrep", "-f", marker], capture_output=True, text=True).stdout.split()


@pytest.mark.parametrize("sig", [signal.SIGINT, signal.SIGTERM])
def test_cancel_leaves_nothing(clip, sig, tmp_path):
    stem = tmp_path / f"cancel_{sig.name}"
    p = subprocess.Popen([CLI, "video", str(clip), "-o", str(stem)], stdout=subprocess.PIPE, text=True)
    events = []
    for line in p.stdout:  # wait until frames are actually flowing through MatAnyone
        events.append(json.loads(line))
        if events[-1]["event"] == "progress" and events[-1]["pct"] >= 15:
            break
    assert len(_alive(str(stem))) >= 2  # python + ffmpeg children are running
    p.send_signal(sig)
    rest = [json.loads(line) for line in p.stdout]
    assert p.wait(timeout=10) == 130
    assert (rest or events)[-1]["event"] == "cancelled"
    time.sleep(0.5)
    assert _alive(str(stem)) == []
    assert list(tmp_path.glob("*")) == []  # no .partial, no half-written .mov
