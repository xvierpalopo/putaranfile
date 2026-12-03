"""Hardware detection, backend choice, profiles and per-OS cancel signals. No models, no GPU needed: everything is injected."""
import json
import signal
import subprocess
import sys

import pytest

sys.path.insert(0, str(__import__("pathlib").Path(__file__).resolve().parents[1]))
from conftest import run_cli
from smart_rembg import hardware, models, runtime

WIN = dict(system="windows", machine="amd64")


@pytest.mark.parametrize("name,vendor", [
    ("NVIDIA GeForce RTX 4060 Laptop GPU", "nvidia"), ("Quadro T1000", "nvidia"), ("AMD Radeon(TM) Graphics", "amd"),
    ("Radeon RX 7800 XT", "amd"), ("Intel(R) UHD Graphics 770", "intel"), ("Intel(R) Arc(TM) A750", "intel"),
    ("Microsoft Basic Render Driver", None), ("Parsec Virtual Display Adapter", None), ("Something Else", None)])
def test_classify(name, vendor):
    assert hardware.classify(name) == vendor


def test_discrete_gpu_beats_integrated():
    hw = hardware.detect(names=["Intel(R) UHD Graphics", "NVIDIA GeForce GTX 1650"], **WIN)
    assert hw["vendor"] == "nvidia" and hw["photo"] == "cuda" and hw["video"] == "cuda" and hw["encoder"] == "h264_nvenc"
    assert [g["vendor"] for g in hw["gpus"]] == ["nvidia", "intel"]


@pytest.mark.parametrize("names,vendor,photo,video,enc", [
    (["AMD Radeon RX 6600"], "amd", "directml", "cpu", "h264_amf"),   # torch stays on CPU on purpose
    (["Intel(R) Iris(R) Xe Graphics"], "intel", "directml", "cpu", "h264_qsv"),
    ([], "cpu", "cpu", "cpu", "libx264"),
    (["Microsoft Basic Render Driver"], "cpu", "cpu", "cpu", "libx264")])
def test_windows_backends(names, vendor, photo, video, enc):
    hw = hardware.detect(names=names, **WIN)
    assert (hw["vendor"], hw["photo"], hw["video"], hw["encoder"]) == (vendor, photo, video, enc)


def test_apple_silicon_keeps_the_measured_choices():
    hw = hardware.detect(system="macos", machine="arm64", names=[])
    assert (hw["vendor"], hw["photo"], hw["video"]) == ("apple", "cpu", "mps")  # BiRefNet: CPU ONNX beats CoreML EP by >20x


def test_device_cpu_overrides_everything():
    hw = hardware.detect("cpu", names=["NVIDIA GeForce RTX 4090"], **WIN)
    assert hw["vendor"] == "cpu" and not hw["accel"] and hw["photo"] == hw["video"] == "cpu" and hw["encoder"] == "libx264"
    assert hw["gpus"][0]["vendor"] == "nvidia"  # still reported, just not used
    with pytest.raises(ValueError):
        hardware.detect("tpu")


def test_onnx_providers():
    ort = ["DmlExecutionProvider", "CUDAExecutionProvider", "CPUExecutionProvider"]
    d = lambda v: {"vendor": v}
    assert hardware.onnx_providers(d("nvidia"), ort, {}) == ["CUDAExecutionProvider", "DmlExecutionProvider", "CPUExecutionProvider"]
    assert hardware.onnx_providers(d("amd"), ort, {}) == ["DmlExecutionProvider", "CPUExecutionProvider"]
    assert hardware.onnx_providers(d("intel"), ["CPUExecutionProvider"], {}) == ["CPUExecutionProvider"]  # CPU-only wheel installed
    assert hardware.onnx_providers(d("cpu"), ort, {}) == ["CPUExecutionProvider"]
    assert hardware.onnx_providers(d("apple"), ["CoreMLExecutionProvider", "CPUExecutionProvider"], {}) == ["CPUExecutionProvider"]
    assert hardware.onnx_providers(d("apple"), ["CoreMLExecutionProvider", "CPUExecutionProvider"], {"SMART_REMBG_EP": "coreml"})[0] \
        == "CoreMLExecutionProvider"


class _Run:
    """Fake subprocess.run: ffmpeg lists `encoders`, and the 1-frame probe succeeds only for `works`."""

    def __init__(self, encoders, works=()):
        self.encoders, self.works = encoders, works

    def __call__(self, cmd, **kw):
        if "-encoders" in cmd:
            return subprocess.CompletedProcess(cmd, 0, " ".join(f" {e} " for e in self.encoders), "")
        return subprocess.CompletedProcess(cmd, 0 if cmd[cmd.index("-c:v") + 1] in self.works else 1, "", "")


def test_pick_h264_probes_the_gpu_encoder_for_real():
    nv = hardware.detect(names=["NVIDIA GeForce RTX 3060"], **WIN)
    assert hardware.pick_h264(nv, "ffmpeg", _Run(["libx264", "h264_nvenc"], works=["h264_nvenc"])) == "h264_nvenc"
    # listed by the build but no NVIDIA driver here: the probe fails, libx264 it is
    assert hardware.pick_h264(nv, "ffmpeg", _Run(["libx264", "h264_nvenc"])) == "libx264"
    # not listed at all
    assert hardware.pick_h264(nv, "ffmpeg", _Run(["libx264"], works=["h264_nvenc"])) == "libx264"
    cpu = hardware.detect("cpu", names=["NVIDIA GeForce RTX 3060"], **WIN)
    assert hardware.pick_h264(cpu, "ffmpeg", _Run(["libx264", "h264_nvenc"], works=["h264_nvenc"])) == "libx264"
    mac = hardware.detect(system="macos", machine="arm64", names=[])
    assert hardware.pick_h264(mac, "ffmpeg", _Run(["h264_videotoolbox"])) == "h264_videotoolbox"  # old behaviour, unchanged
    assert hardware.pick_h264(mac, "ffmpeg", _Run(["libx264", "h264_videotoolbox"])) == "libx264"


def test_h264_options_cover_every_encoder():
    for enc in ("libx264", "h264_nvenc", "h264_amf", "h264_qsv", "h264_videotoolbox"):
        o = hardware.h264_options(enc)
        assert o[:2] == ["-c:v", enc] and o[-2:] == ["-movflags", "+faststart"]


def test_cancel_signals_per_os():
    assert runtime.cancel_signal_names("win32") == ("SIGINT", "SIGTERM", "SIGBREAK")
    assert runtime.cancel_signal_names("darwin") == ("SIGINT", "SIGTERM", "SIGHUP") == runtime.cancel_signal_names("linux")
    assert all(isinstance(s, signal.Signals) for s in runtime.cancel_signals())  # every name exists on THIS os


def test_profiles_pick_models():
    assert models.PROFILES["core"] == [] and models.PROFILES["photo"] == ["BiRefNet-general.onnx"]
    assert set(models.PROFILES["full"]) == set(models.FILES)


def test_setup_core_downloads_nothing(tmp_path):
    code, ev, _ = run_cli("setup", "--profile", "core", env={"SMART_REMBG_MODELS": str(tmp_path / "m")})
    assert code == 0 and ev[-1]["event"] == "done" and not (tmp_path / "m").exists()


def test_doctor_profiles(tmp_path):
    empty = {"SMART_REMBG_MODELS": str(tmp_path / "none")}
    _, core, _ = run_cli("doctor", "--profile", "core", env=empty)
    assert core[0]["ok"] and core[0]["info"]["profile"] == "core"
    code, photo, _ = run_cli("doctor", "--profile", "photo", env=empty)
    assert code == 3 and photo[0]["missing"] == ["model BiRefNet-general.onnx"]  # only the photo model; no torch, no MatAnyone
    _, full, _ = run_cli("doctor", env=empty)
    assert "vendor/MatAnyone" in full[0]["missing"] or "model matanyone/model.safetensors" in full[0]["missing"]


def test_detect_hardware_flag_is_stdlib_only():
    r = subprocess.run([sys.executable, "-P", "-m", "smart_rembg", "--detect-hardware", "--device", "cpu"], capture_output=True, text=True,
                       env={"PYTHONPATH": str(__import__("pathlib").Path(__file__).resolve().parents[1]), "PATH": "/usr/bin:/bin"})
    hw = json.loads(r.stdout)
    assert r.returncode == 0 and hw["vendor"] == "cpu" and hw["override"] == "cpu" and {"os", "photo", "video", "encoder"} <= set(hw)
    bad = subprocess.run([sys.executable, "-P", "-m", "smart_rembg", "--detect-hardware", "--device", "tpu"], capture_output=True, text=True,
                         env={"PYTHONPATH": str(__import__("pathlib").Path(__file__).resolve().parents[1])})
    assert bad.returncode == 2


def test_hevc_alpha_refused_off_macos(tmp_path, monkeypatch):
    from smart_rembg import cli

    src = tmp_path / "a.mp4"
    src.write_bytes(b"x")
    monkeypatch.setattr(cli, "IS_MAC", False)
    monkeypatch.setattr(cli, "_need_models", lambda *_: None)
    monkeypatch.setattr(cli.models, "VENDOR", tmp_path)
    (tmp_path / "matanyone").mkdir()
    with pytest.raises(cli.Fail) as e:
        cli._video(type("A", (), {"input": str(src), "format": "hevc-alpha", "output": str(tmp_path / "o"), "max_size": 720,
                                  "edge_mode": "standar", "device": "auto"}))
    assert e.value.exit_code == 2 and "webm-alpha" in str(e.value)
