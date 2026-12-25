"""What a client sees of motion.capture on a running Gaea: acceptance-motion.py <engine url> <mes-conformance> <out dir>"""
import json, math, struct, subprocess, sys, time, urllib.error, urllib.request
from pathlib import Path

URL, SUITE, OUT = sys.argv[1], sys.argv[2], Path(sys.argv[3])
V = OUT / "videos"; V.mkdir(parents=True, exist_ok=True)
HEAD = {"MES-Version": "0.1", "Content-Type": "application/json"}

def http(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    try:
        with urllib.request.urlopen(urllib.request.Request(URL + path, data, HEAD, method=method), timeout=120) as r: return r.status, r.read()
    except urllib.error.HTTPError as e: return e.code, e.read()

def check(name, ok, note=""):
    print(("PASS  " if ok else "FAIL  ") + name + (f" ({note})" if note else ""), flush=True); return ok

def ffmpeg(*args): subprocess.run(["ffmpeg", "-v", "error", "-y", *map(str, args)], check=True)

def job(video, media="video/mp4", wait=True, **params):
    with urllib.request.urlopen(urllib.request.Request(URL + "/mes/v0/uploads", Path(video).read_bytes(), HEAD | {"Content-Type": media}, method="POST")) as up: upload = json.load(up)["upload_id"]
    body = {"operation": "motion.capture", "inputs": {"video": {"upload": upload}}, "params": params}
    status, raw = http("POST", "/mes/v0/jobs", body); j = json.loads(raw)
    if status >= 400: return j.get("error", j) | {"status": status}
    while wait and j["state"] not in ("holding", "purged"): j = json.loads(http("GET", f"/mes/v0/jobs/{j['id']}?wait=10")[1])
    return j

def output(j, name): return next((o for o in j["result"]["outputs"] if o["name"] == name), None)

def clip(j, name):
    raw = http("GET", output(j, "motion")["href"])[1]; (OUT / f"{name}.vrma").write_bytes(raw)
    n = struct.unpack("<I", raw[12:16])[0]; g = json.loads(raw[20:20 + n]); b = raw[28 + n:]
    def acc(i):
        a = g["accessors"][i]; v = g["bufferViews"][a["bufferView"]]; w = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}[a["type"]]; at = v.get("byteOffset", 0) + a.get("byteOffset", 0)
        f = struct.unpack(f"<{a['count'] * w}f", b[at:at + a["count"] * w * 4]); return [f[k:k + w] for k in range(0, len(f), w)]
    an = g["animations"][0]; bones = {v["node"]: k for k, v in g["extensions"]["VRMC_vrm_animation"]["humanoid"]["humanBones"].items()}
    tracks = {(bones[c["target"]["node"]], c["target"]["path"]): acc(an["samplers"][c["sampler"]]["output"]) for c in an["channels"]}
    return g, tracks

def swing(tracks, bone):  # degrees between the lowest and the highest turn of an arm
    a = [math.degrees(2 * math.atan2(q[2], q[3])) for q in tracks[bone, "rotation"]]; return max(a) - min(a)

wave = V / "wave.mp4"; subprocess.run([SUITE, "person", wave], check=True)
ENC = ["-c:v", "libx264", "-crf", "12", "-pix_fmt", "yuv420p"]
ffmpeg("-stream_loop", 3, "-i", wave, *ENC, V / "long.mp4")                                             # 6 s
ffmpeg("-i", V / "long.mp4", "-vf", "drawbox=c=gray:t=fill:enable='between(t,2,3.49)'", *ENC, V / "gone.mp4")  # out of sight from 2 s to 3.5 s
ffmpeg("-f", "lavfi", "-i", "color=gray:s=320x240:r=24:d=2", *ENC, V / "room.mp4")
ffmpeg("-i", wave, "-vf", "transpose=2", *ENC, V / "side.mp4"); ffmpeg("-display_rotation:v:0", -90, "-i", V / "side.mp4", "-c", "copy", V / "turned.mov")
ffmpeg("-i", wave, "-c:v", "prores_ks", V / "prores.mov")

ops = {o["operation"]: o for o in json.loads(http("GET", "/mes/v0/operations")[1])["operations"]}
d = ops.get("motion.capture"); check("Gaea offers motion.capture", d is not None, ", ".join(sorted(ops)))
print("      " + json.dumps({k: d[k] for k in ("title", "profile", "profile_version", "outputs", "limits")}))

j = job(wave); assert j.get("outcome") == "succeeded", j
g, t = clip(j, "wave"); plain = t; o = output(j, "motion"); c = output(j, "contacts")
print("      " + json.dumps({"motion": {k: o.get(k) for k in ("kind", "media_type", "fps", "frames", "duration_s", "bones", "bytes")}, "effective": j["result"]["effective"], "warnings": [w["code"] for w in j.get("warnings", [])]}))
check("a waving person becomes a clip that waves", swing(t, "leftUpperArm") > 20 or swing(t, "rightUpperArm") > 20, f"{swing(t, 'leftUpperArm'):.0f}° and {swing(t, 'rightUpperArm'):.0f}°")
check("the clip is as long as the video and says so", abs(o["duration_s"] - 1.5) < 0.05 and o["frames"] == len(t["hips", "translation"]), f"{o['duration_s']} s, {o['frames']} frames")
check("contacts come as a value with the clip's frames", c and c.get("value", {}).get("frames") == o["frames"])
check("the file says it is AI-generated, and by what", g["asset"]["extras"]["mes"]["ai_generated"] is True and g["asset"]["extras"]["mes"]["model"] == "Demo motion", json.dumps(g["asset"]))

j = job(V / "long.mp4", start_s=1, end_s=4); _, t = clip(j, "part")
check("a part of the video: 1 to 4 s", abs(output(j, "motion")["duration_s"] - 3) < 0.05 and j["result"]["effective"]["start_s"] == 1 and j["result"]["effective"]["end_s"] == 4)
j = job(V / "gone.mp4"); lost = j["result"]["effective"].get("lost", [])
check("somebody out of sight for a while is a clip with the gap named", j["outcome"] == "succeeded" and "person_lost" in [w["code"] for w in j["warnings"]] and len(lost) == 1 and abs(lost[0]["start_s"] - 2) < 0.1 and abs(lost[0]["end_s"] - 3.5) < 0.1, json.dumps(lost))
j = job(V / "room.mp4"); e = j.get("error", {})
check("an empty room is input_invalid, person_not_found", (e.get("code"), e.get("reason"), e.get("param")) == ("input_invalid", "person_not_found", "video"), e.get("message", ""))
j = job(wave, subject={"x": 0.02, "y": 0.02}); e = j.get("error", {})
check("pointing at an empty corner is person_not_found on subject", (e.get("code"), e.get("reason"), e.get("param")) == ("input_invalid", "person_not_found", "subject"), e.get("message", ""))
j = job(V / "long.mp4", end_s=9); e = j.get("error", j)
check("an end past the video is out_of_limits, before the worker", e.get("code") == "out_of_limits" and e.get("param") == "end_s", e.get("message", ""))
j = job(wave, camera="free"); e = j.get("error", j)
check("a moving camera, which the offer doesn't take, is refused", e.get("code") in ("unsupported_parameter", "out_of_limits"), f"{e.get('code')}: {e.get('message', '')}")
for name, media in (("turned.mov", "video/quicktime"), ("prores.mov", "video/quicktime")):
    j = job(V / name, media); ok = j.get("outcome") == "succeeded"; off = None
    if ok:
        _, t = clip(j, name.split(".")[0]); a, b = plain["leftUpperArm", "rotation"], t["leftUpperArm", "rotation"]
        off = max(abs(math.degrees(2 * math.atan2(p[2], p[3]) - 2 * math.atan2(q[2], q[3]))) for p, q in zip(a, b))
    check(f"{name}: the same person, upright", ok and off < 12, f"arms within {off:.1f}°" if ok else json.dumps(j.get("error", j))[:200])
# Cancelling, a second into a minute of 720p.
ffmpeg("-stream_loop", 39, "-i", wave, "-t", 59, "-vf", "scale=960:720", "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p", V / "minute.mp4")
at = time.time(); whole = job(V / "minute.mp4"); took = time.time() - at
check("a minute of video, whole", whole.get("outcome") == "succeeded" and abs(output(whole, "motion")["duration_s"] - 59) < 0.1, f"{took:.1f} s, contacts of {output(whole, 'contacts').get('bytes')} bytes" if whole.get("result") else json.dumps(whole.get("error", whole))[:300])
j = job(V / "minute.mp4", wait=False)
while j["state"] != "running": time.sleep(0.05); j = json.loads(http("GET", f"/mes/v0/jobs/{j['id']}")[1])
time.sleep(min(1, took / 4)); at = time.time(); s, _ = http("DELETE", f"/mes/v0/jobs/{j['id']}"); j = json.loads(http("GET", f"/mes/v0/jobs/{j['id']}?wait=10")[1])
check("a job cancelled halfway ends as cancelled", s == 200 and j.get("outcome") == "cancelled", f"HTTP {s}, {j.get('outcome')} after {time.time() - at:.2f} s")
check("and the next one runs", job(wave).get("outcome") == "succeeded")
def rpc(method, params, session=None):
    h = HEAD | {"Accept": "application/json, text/event-stream"} | ({"Mcp-Session-Id": session} if session else {})
    body = {"jsonrpc": "2.0", "method": method, "params": params} | ({} if method.startswith("notifications") else {"id": 1})
    with urllib.request.urlopen(urllib.request.Request(URL + "/mes/v0/mcp", json.dumps(body).encode(), h, method="POST")) as r: raw = r.read().decode(); sid = r.headers.get("Mcp-Session-Id")
    text = next((l[5:] for l in raw.splitlines() if l.startswith("data:") and l[5:].strip()), raw); return (json.loads(text) if text.strip() else None), sid
_, sid = rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "acceptance-motion", "version": "1"}}); rpc("notifications/initialized", {}, sid)
tool = next((t for t in rpc("tools/list", {}, sid)[0]["result"]["tools"] if t["name"] == "motion_capture"), None)
check("an agent sees it over MCP as motion_capture", tool is not None, json.dumps(tool)[:500])
(OUT / "descriptor.json").write_text(json.dumps(d, indent=1))
