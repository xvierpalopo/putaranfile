"""NDJSON events + the registry that makes cancel clean (children killed, partial files removed)."""
import json
import os
import signal
import subprocess
import sys

PARTIALS: list[str] = []  # temp outputs; renamed on success, deleted on cancel/failure
CHILDREN: list[subprocess.Popen] = []  # ffmpeg processes; killed on cancel


class Fail(Exception):
    def __init__(self, code: str, message: str, exit_code: int = 1):
        super().__init__(message)
        self.code, self.exit_code = code, exit_code


_events = None


def claim_stdout() -> None:
    """Keep the real stdout for events only; stray prints from libraries (even native ones) go to stderr."""
    global _events
    _events = os.fdopen(os.dup(1), "w", buffering=1)
    os.dup2(2, 1)
    sys.stdout = sys.stderr


def emit(event: str, **fields) -> None:
    try:
        out = _events or sys.stdout
        out.write(json.dumps({"event": event, **fields}) + "\n")
        out.flush()
    except BrokenPipeError:  # parent is gone: nobody to report to
        os._exit(130)


def partial(final: str) -> str:
    tmp = f"{final}.partial"
    PARTIALS.append(tmp)
    return tmp


def sweep(prefix: str) -> None:
    """Delete `.partial` leftovers of a previous run that was SIGKILLed or crashed (no chance to clean up)."""
    import glob

    for f in glob.glob(glob.escape(prefix) + "*.partial"):
        os.remove(f)


def finish(tmp: str, final: str) -> None:
    os.replace(tmp, final)
    PARTIALS.remove(tmp)


def spawn(cmd: list[str], **kw) -> subprocess.Popen:
    p = subprocess.Popen(cmd, **kw)
    CHILDREN.append(p)
    return p


def cleanup() -> None:
    for p in CHILDREN:
        if p.poll() is None:
            p.kill()
    for p in CHILDREN:
        try:
            p.wait(timeout=2)
        except Exception:
            pass
    for f in PARTIALS:
        try:
            os.remove(f)
        except FileNotFoundError:
            pass
    PARTIALS.clear()


def cancel_signal_names(platform: str = sys.platform) -> tuple[str, ...]:
    """What means "cancel" on this OS. Windows has no SIGHUP; Ctrl+Break arrives as SIGBREAK. (The Windows app itself ends a
    job by closing its Job Object, which kills the whole tree: the next run's `sweep` removes any `.partial` that leaves.)"""
    return ("SIGINT", "SIGTERM", "SIGBREAK") if platform == "win32" else ("SIGINT", "SIGTERM", "SIGHUP")


def cancel_signals() -> list:
    return [getattr(signal, n) for n in cancel_signal_names()]
