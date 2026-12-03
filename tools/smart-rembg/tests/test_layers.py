"""Layered model lookup (bundled -> app data -> ~/.u2net) with exact sizes and pinned SHA256. No network, no real models."""
import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

from smart_rembg import models

NAME = "BiRefNet-general.onnx"


@pytest.fixture(autouse=True)
def no_checkout_models(tmp_path, monkeypatch):
    monkeypatch.setattr(models, "ROOT", tmp_path / "checkout")  # this machine's own models/ must not satisfy a lookup


def _file(root, name=NAME, size=None):
    f = root / "smart-rembg" / "models" / name
    f.parent.mkdir(parents=True, exist_ok=True)
    with open(f, "wb") as fh:
        fh.truncate(size if size is not None else models.FILES[name][1])  # sparse: the exact size without 1 GB of disk
    return f


def test_bundled_wins_over_app_data_and_a_short_file_is_ignored(tmp_path):
    env = {"PUTARANFILE_BUNDLED": str(tmp_path / "b"), "PUTARANFILE_HOME": str(tmp_path / "h")}
    assert models.missing(["BiRefNet-general.onnx"], env) == [NAME]
    _file(tmp_path / "h", size=1_000)  # half-downloaded: not a model
    assert models.locate(NAME, env) is None
    h = _file(tmp_path / "h")
    assert models.locate(NAME, env) == h
    b = _file(tmp_path / "b")
    assert models.locate(NAME, env) == b and models.missing([NAME], env) == []


def test_matanyone_files_must_sit_in_one_directory(tmp_path):
    env = {"PUTARANFILE_BUNDLED": str(tmp_path / "b"), "PUTARANFILE_HOME": str(tmp_path / "h")}
    _file(tmp_path / "b", "matanyone/model.safetensors")
    _file(tmp_path / "h", "matanyone/config.json")  # weights and config in different layers: from_pretrained would fail
    assert set(models.missing(["matanyone/model.safetensors", "matanyone/config.json"], env)) == {"matanyone/model.safetensors", "matanyone/config.json"}
    _file(tmp_path / "b", "matanyone/config.json")
    assert models.missing(["matanyone/model.safetensors", "matanyone/config.json"], env) == []


def test_setup_never_downloads_over_a_bundled_model_and_checks_its_sha256(tmp_path):
    scripts = tmp_path / "scripts"  # a copy of the package, so its own `models/` is empty like in a fresh app
    shutil.copytree(Path(models.__file__).parent, scripts / "smart_rembg", ignore=shutil.ignore_patterns("__pycache__"))
    _file(tmp_path / "b")  # the exact size but zeros: not the pinned model
    env = {"PATH": os.environ["PATH"], "PYTHONPATH": str(scripts), "PUTARANFILE_BUNDLED": str(tmp_path / "b"),
           "PUTARANFILE_HOME": str(tmp_path / "h"), "HOME": str(tmp_path / "nohome")}
    r = subprocess.run([sys.executable, "-P", "-m", "smart_rembg", "setup", "--profile", "photo"], capture_output=True, text=True, env=env, timeout=120)
    events = [json.loads(l) for l in r.stdout.splitlines()]
    assert r.returncode == 3 and [e["event"] for e in events] == ["error"] and events[0]["code"] == "E_MODEL_MISSING", r.stderr
    assert not (tmp_path / "h" / "smart-rembg").exists()  # nothing downloaded over it, nothing written


def _fake_model(monkeypatch, content: bytes):
    monkeypatch.setitem(models.FILES, NAME, ("http://invalid.example/m", len(content)))
    monkeypatch.setitem(models.SHA256, NAME, hashlib.sha256(content).hexdigest())


def test_u2net_copy_is_adopted_only_when_the_sha256_matches(tmp_path, monkeypatch):
    content = b"x" * 4096
    _fake_model(monkeypatch, content)
    env = {"PUTARANFILE_HOME": str(tmp_path / "h")}
    u2 = tmp_path / "user" / ".u2net"
    u2.mkdir(parents=True)
    (u2 / "BiRefNet-general-epoch_244.onnx").write_bytes(b"y" * 4096)  # same size, other bytes: another export, must be refused
    assert models.adopt_u2net(NAME, env, tmp_path / "user") is None and not (tmp_path / "h").exists()
    (u2 / "BiRefNet-general.onnx").write_bytes(content)
    got = models.adopt_u2net(NAME, env, tmp_path / "user")
    assert got == tmp_path / "h" / "smart-rembg" / "models" / NAME and got.read_bytes() == content
    assert os.path.samefile(got, u2 / "BiRefNet-general.onnx")  # hard link: no second copy on disk
    assert not list(got.parent.glob("*.part"))


def test_download_refuses_a_file_with_the_wrong_sha256(tmp_path, monkeypatch):
    content = b"z" * 2048
    _fake_model(monkeypatch, content)
    monkeypatch.setitem(models.SHA256, NAME, "0" * 64)
    served = tmp_path / "served.bin"
    served.write_bytes(content)
    monkeypatch.setitem(models.FILES, NAME, (served.as_uri(), len(content)))
    env = {"SMART_REMBG_MODELS": str(tmp_path / "m")}
    try:
        models.download(NAME, lambda *_: None, env)
        raise AssertionError("must refuse")
    except RuntimeError as e:
        assert "SHA256" in str(e)
    assert not (tmp_path / "m" / NAME).exists() and not (tmp_path / "m" / (NAME + ".part")).exists()


def _serve(tmp_path, monkeypatch, content: bytes):
    served = tmp_path / "served.bin"
    served.write_bytes(content)
    monkeypatch.setitem(models.FILES, NAME, (served.as_uri(), len(content)))
    monkeypatch.setitem(models.SHA256, NAME, hashlib.sha256(content).hexdigest())


def test_ensure_replaces_a_wrong_copy_in_app_data_but_keeps_a_verified_one(tmp_path, monkeypatch):
    content = b"good model bytes" * 100
    _serve(tmp_path, monkeypatch, content)
    env = {"PUTARANFILE_HOME": str(tmp_path / "h")}
    dst = tmp_path / "h" / "smart-rembg" / "models" / NAME
    dst.parent.mkdir(parents=True)
    dst.write_bytes(b"x" * len(content))  # exact size, other bytes: not the model
    got = []
    models.ensure([NAME], lambda n, p: got.append(p), env, tmp_path / "nohome")
    assert dst.read_bytes() == content and got, "a copy with the right size but the wrong SHA256 is replaced"
    got.clear()
    models.ensure([NAME], lambda n, p: got.append(p), env, tmp_path / "nohome")
    assert not got, "a verified copy is not fetched again"


def test_ensure_never_downloads_over_a_bad_bundled_copy(tmp_path, monkeypatch):
    content = b"good model bytes" * 100
    _serve(tmp_path, monkeypatch, content)
    env = {"PUTARANFILE_BUNDLED": str(tmp_path / "b"), "PUTARANFILE_HOME": str(tmp_path / "h")}
    bad = tmp_path / "b" / "smart-rembg" / "models" / NAME
    bad.parent.mkdir(parents=True)
    bad.write_bytes(b"y" * len(content))
    with pytest.raises(RuntimeError, match="reinstall the app"):
        models.ensure([NAME], lambda *_: None, env, tmp_path / "nohome")
    assert bad.read_bytes() == b"y" * len(content) and not (tmp_path / "h").exists()
