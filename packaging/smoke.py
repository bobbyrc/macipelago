"""Runs the bundled helper from a runtime folder on one CPU architecture.

Usage: python3 packaging/smoke.py --resources build/runtime --arch arm64|x86_64
The helper's environment mirrors HelperConfig.bundled in the app.
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

FIXTURE = Path(__file__).resolve().parent / "fixtures" / "emerald-seed100.jsonl"
IMPORT_CHECK = """
import sys, NetUtils, _speedups
assert 'pyximport' not in sys.modules, 'pyximport was loaded'
assert _speedups.__file__.startswith(sys.argv[1]), _speedups.__file__
"""


def fail(msg: str, stderr: str = "") -> None:
    print(f"smoke: FAIL: {msg}", file=sys.stderr)
    if stderr:
        print(stderr[-3000:], file=sys.stderr)
    sys.exit(1)


def helper_env(res: Path, user_dir: str) -> dict:
    env = {k: v for k, v in os.environ.items() if not k.startswith("PYTHON")}
    env.update(SKIP_REQUIREMENTS_UPDATE="1", PYTHONPATH=str(res / "Archipelago"), PYTHONNOUSERSITE="1",
               PYTHONDONTWRITEBYTECODE="1", PALLAGO_AP_USER_DIR=user_dir)
    return env


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--resources", required=True)
    ap.add_argument("--arch", required=True, choices=["arm64", "x86_64"])
    a = ap.parse_args()
    res = Path(a.resources).resolve()
    if not (res / "python/bin/python3.13").exists():
        fail(f"{res}/python/bin/python3.13 does not exist")
    cmd = ["arch", f"-{a.arch}", str(res / "python/bin/python3.13")]
    user_dir = tempfile.mkdtemp(prefix="pallago-smoke-")
    env = helper_env(res, user_dir)

    r = subprocess.run([*cmd, "-c", IMPORT_CHECK, str(res / "Archipelago")], env=env, cwd=user_dir,
                       capture_output=True, text=True)
    if r.returncode:
        fail("import check", r.stderr)

    marker = Path(tempfile.mkdtemp(prefix="pallago-marker-")) / "marker"
    marker.write_text("")
    marker_mtime = marker.stat().st_mtime
    lines = FIXTURE.read_text()
    with tempfile.TemporaryFile(mode="w+") as err:  # a file, not a pipe: noisy stderr must never block the helper
        t = time.perf_counter()
        proc = subprocess.Popen([*cmd, str(res / "helper/availability_helper.py")], stdin=subprocess.PIPE,
                                stdout=subprocess.PIPE, stderr=err, text=True, cwd=user_dir, env=env)
        proc.stdin.write(lines)
        proc.stdin.close()
        first_line = proc.stdout.readline()
        first_reply = time.perf_counter() - t
        out = first_line + proc.stdout.read()
        proc.wait(timeout=120)
        err.seek(0)
        stderr = err.read()
    if proc.returncode:
        fail(f"helper exited {proc.returncode}", stderr)
    events = [json.loads(l) for l in out.splitlines()]
    if len(events) != 2 or any(e.get("event") != "available" for e in events):
        fail(f"expected 2 available events, got {events!r:.500}", stderr)
    first, second = set(events[0]["locations"]), set(events[1]["locations"])
    if not first or not first <= second:
        fail(f"first reply ({len(first)}) is not a non-empty subset of the second ({len(second)})", stderr)
    if not (Path(user_dir) / "host.yaml").exists():
        fail("host.yaml missing from the user dir", stderr)
    newer = [str(p) for p in res.rglob("*") if p.is_file() and p.stat().st_mtime > marker_mtime]
    if newer:
        fail(f"files under --resources changed during the run: {newer[:10]}", stderr)
    if first_reply >= 30:
        fail(f"first reply took {first_reply:.1f}s", stderr)
    print(f"smoke ok: arch={a.arch} first reply {first_reply:.1f}s, {len(first)} then {len(second)} locations")


if __name__ == "__main__":
    main()
