#!/usr/bin/env python3
"""AB-T-0783 through the app: a job cancelled while its model loads, and the job behind it.

A fresh headless Gaea with a home and a port of its own, gaea-plugin-flux2-klein from GitHub. Each round:
  1. a new Gaea, so the model isn't loaded;
  2. job 1, klein-4b-base at 512² in 28 steps (about 25 s), submitted over MES and cancelled as soon as MES says `preparing`;
  3. job 2, the same model and size in 4 steps, submitted right after.
The worker's session is followed as it is written, so each line gets the time it appeared. Prints one JSON line a round
and copies each round's session to the evidence folder. It reports; it doesn't judge which behaviour is right.

  cancel-check.py <Gaea.app> <evidence dir> [rounds]      MODELS (a models root), PORT, GAEA_GITHUB_TOKEN

AT=run cancels job 1 once it is drawing (its first `denoise` line) instead of during the load.
Rounds 0 starts a new home and only installs the plugin (no GPU); a run with rounds then uses that home.
"""
import glob, json, os, shutil, subprocess, sys, time, urllib.error, urllib.request

app, out, rounds = sys.argv[1], sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 2
models = os.environ.get("MODELS", "/Volumes/DEV_VOL1/Models")
at_run = os.environ.get("AT") == "run"
port = int(os.environ.get("PORT", "17792"))
assert port != 17630, "17630 is the operator's Gaea"
gaea, cli = f"{app}/Contents/MacOS/Gaea", f"{app}/Contents/Helpers/gaea"
root = os.path.dirname(os.path.realpath(__file__)) + "/../../.."
home = f"/tmp/gc{port}"
env = dict(os.environ, GAEA_HOME=home)
os.makedirs(out, exist_ok=True)


def mes(method, path, body=None):
    r = urllib.request.Request(f"http://127.0.0.1:{port}/mes/v0{path}", method=method,
                               data=json.dumps(body).encode() if body is not None else None,
                               headers={"MES-Version": "0.1", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(r, timeout=60) as a:
            return a.status, json.loads(a.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def generate(steps, seed):
    return {"operation": "image.generate", "model": "klein-4b-base",
            "inputs": {"prompt": "a red bicycle against a brick wall"},
            "extensions": {"x-klein.steps": steps},
            "params": {"seed": seed, "size": {"width": 512, "height": 512}}}


class Session:
    """The plugin's session, each line with the time it appeared."""
    def __init__(self): self.lines, self.pos, self.path = [], 0, None

    def read(self):
        found = sorted(glob.glob(f"{home}/Logs/sessions/com.xocialize.gaea.flux2-klein*.gpp"), key=os.path.getmtime)
        if not found: return
        if self.path != found[-1]: self.path, self.pos = found[-1], 0
        with open(self.path) as f:
            f.seek(self.pos); text = f.read()
        whole = text[:text.rfind("\n") + 1]
        self.pos += len(whole.encode())
        for line in whole.splitlines():
            if line[:2] in ("H ", "W "): self.lines.append((time.time(), line[0], json.loads(line[2:])))

    def about(self, job):
        """(time, who, type or error code) for a job's lines and the replies to its run."""
        mine = lambda m: (m.get("job") or "").startswith(job + "-")  # Gaea numbers a job's model calls: job_…-1
        runs = {m["id"] for _, w, m in self.lines if w == "H" and mine(m) and m["type"] == "run"}
        return [(t, w, m["type"] + (f" {m.get('code') or (m.get('error') or {}).get('code')}" if m["type"] == "error" else ""))
                for t, w, m in self.lines
                if m["type"] != "progress" and (mine(m) or m.get("re") in runs)]


def one(n):
    shutil.rmtree(f"{home}/Logs/sessions", ignore_errors=True)
    with open(f"{out}/gaea-{n}.out", "w") as log:
        server = subprocess.Popen([gaea, "--headless", "--port", str(port), "--no-advertise", "--models-root", models],
                                  env=env, stdout=log, stderr=subprocess.STDOUT)
    try:
        for _ in range(150):
            if os.path.exists(f"{home}/operator.sock"):
                try: mes("GET", "/health"); break
                except OSError: pass
            time.sleep(0.2)
        if n == 0:
            got = subprocess.run([cli, "plugins", "add", "https://github.com/xocialize-code/gaea-plugin-flux2-klein"],
                                 env=env, capture_output=True, text=True)
            print((got.stdout + got.stderr).strip().splitlines()[0], flush=True)
            return
        for _ in range(100):
            if any(o["operation"] == "image.generate" for o in mes("GET", "/operations")[1]["operations"]): break
            time.sleep(0.2)
        s = Session()
        t0 = time.time()
        code, first = mes("POST", "/jobs", generate(28, 5)); assert code < 300, first
        stages = []
        while True:
            s.read(); j = mes("GET", f"/jobs/{first['id']}")[1]
            stage = (j.get("progress") or {}).get("stage") or j["state"]
            if not stages or stages[-1] != stage: stages.append(stage)
            if at_run:
                if any(m["type"] == "progress" and m.get("stage") == "denoise" for _, _, m in s.lines): break
                assert j["state"] not in ("holding", "purged"), j
                time.sleep(0.02); continue
            # Prepare is out, so the load has begun.
            if stage == "preparing" and any(w == "H" and m["type"] == "prepare" for _, w, m in s.lines): break
            # MES says `running` for a moment before Gaea starts the load; a `run` line means the window was missed.
            assert j["state"] not in ("holding", "purged") and not s.about(first["id"]), ("no window to cancel in", stages, j)
            time.sleep(0.02)
        t1 = time.time(); code, cancelled = mes("DELETE", f"/jobs/{first['id']}"); assert code < 300, (code, cancelled)
        t2 = time.time(); code, second = mes("POST", "/jobs", generate(4, 6)); assert code < 300, second
        while True:
            s.read(); j2 = mes("GET", f"/jobs/{second['id']}")[1]
            if j2["state"] in ("holding", "purged"): break
            time.sleep(0.05)
        time.sleep(0.5); s.read()
        j1 = mes("GET", f"/jobs/{first['id']}")[1]
        prepared = next((t for t, w, m in s.lines if w == "W" and m["type"] == "prepared"), None)
        downloads = sum(1 for _, w, m in s.lines if m["type"] == "materialize_progress" or m.get("stage") == "downloading")
        a, b = s.about(first["id"]), s.about(second["id"])
        ran = next(t for t, w, k in b if (w, k) == ("H", "run"))
        report = {"round": n, "stages_before_cancel": stages, "cancel_at_s": round(t1 - t0, 2),
                  "load_done_at_s": prepared and round(prepared - t0, 2), "download_lines": downloads,
                  "job1": {"outcome": j1.get("outcome"), "session": [f"{w} {k} @{t - t0:.2f}" for t, w, k in a]},
                  "job2": {"outcome": j2.get("outcome"), "session": [f"{w} {k} @{t - t0:.2f}" for t, w, k in b],
                           "submit_to_run_s": round(ran - t2, 2),
                           "load_done_to_run_s": prepared and round(ran - prepared, 2)}}
    finally:
        server.terminate(); server.wait(60)
    kept = f"{out}/session-{n}.gpp"
    shutil.copy(s.path, kept)
    v = subprocess.run([sys.executable, f"{root}/tools/validate.py", "--transcript", kept], capture_output=True, text=True)
    report["validate"] = (v.returncode, [l for l in (v.stdout + v.stderr).strip().splitlines() if l.strip()][-2:])
    print(json.dumps(report, indent=1, ensure_ascii=False), flush=True)


version = subprocess.run([gaea, "--version"], capture_output=True, text=True).stdout.strip()
print(f"# Gaea {version} at {os.path.realpath(app)}, {time.strftime('%FT%TZ', time.gmtime())}", flush=True)
if rounds == 0:
    shutil.rmtree(home, ignore_errors=True); os.makedirs(home); one(0)
for n in range(1, rounds + 1): one(n)
