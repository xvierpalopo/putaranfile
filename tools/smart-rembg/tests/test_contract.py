"""CLI contract: exit codes + the last NDJSON event. No models needed."""
from conftest import run_cli


def test_photo_missing_input(tmp_path):
    code, ev, _ = run_cli("photo", tmp_path / "nope.jpg", "-o", tmp_path / "o.png")
    assert code == 2 and ev[-1]["event"] == "error" and ev[-1]["code"] == "E_INPUT"


def test_photo_without_models(tmp_path):
    src = tmp_path / "a.jpg"
    src.write_bytes(b"x")
    code, ev, _ = run_cli("photo", src, "-o", tmp_path / "o.png", env={"SMART_REMBG_MODELS": str(tmp_path / "empty")})
    assert code == 3 and ev[-1]["code"] == "E_MODEL_MISSING"


def test_video_missing_input(tmp_path):
    code, ev, _ = run_cli("video", tmp_path / "nope.mp4", "-o", tmp_path / "o")
    assert code == 2 and ev[-1]["code"] == "E_INPUT"


def test_bad_args_exit_2():
    code, _, err = run_cli("video")
    assert code == 2 and "usage" in err.lower()


def test_doctor_emits_one_event():
    _, ev, _ = run_cli("doctor")
    assert [e["event"] for e in ev] == ["doctor"] and "ok" in ev[0] and isinstance(ev[0]["missing"], list)
