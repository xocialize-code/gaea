#!/bin/zsh
# AB-T-0729's acceptance, with AB-A-0358's two jobs (MES Base §10.1, RFC 0012; media-engine-spec 0.17.0 and
# pixel-agency-normalizer 0.6.0): a result says what ran, from `provenance` alone and with no `x-gaea` key read.
#
#   A. FLUX.2 Klein and the Forge pack from GitHub, the default budget:
#      - offers carry `port_license`;
#      - a Fill with a prompt: `provenance.model` is `klein-4b` with `quant` (`bf16`) and `port_license`;
#      - a Fill with no prompt: `lama-inpaint` with its own;
#      - an Extend to the right with a prompt, and one on four sides: each is either painted by Klein, with LaMa listed
#        as a helper with the role `seam` and its own quant and port licence, or a fallback, where `provenance.model` is
#        `lama-inpaint`, `substituted_for` names `klein-4b` with no licence, and the job warns `model_fallback` and not
#        `prompt_ignored`. Which one a job is isn't fixed, so both shapes are accepted and the log says which ran.
#   B. A 24 GB budget: the same Fill's `quant` is `int8`, the lane that fits.
#
#   tools/acceptance-what-ran.sh <short-work-dir> <evidence-dir>
#
# Needs APP (default dist/Gaea.app; or GAEA and CLI), GAEA_GITHUB_TOKEN and MODELS (default /Volumes/DEV_VOL1/Models)
# with Klein 4B and LaMa. It runs five jobs on the GPU.
set -uo pipefail
cd "${0:A:h}/.."
WORK=${1:?work dir}; OUT=${2:?evidence dir}
APP=${APP:-dist/Gaea.app}
GAEA=${GAEA:-$APP/Contents/MacOS/Gaea}; CLI=${CLI:-$APP/Contents/Helpers/gaea}
MODELS=${MODELS:-/Volumes/DEV_VOL1/Models}
ORG=https://github.com/xocialize-code
mkdir -p "$OUT"; rm -rf "$WORK"; mkdir -p "$WORK"
LOG="$OUT/acceptance.log"; : > "$LOG"
pass=0; fail=0
say() { print -r -- "$*" | tee -a "$LOG" }
check() { local name=$1; shift; if "$@" >> "$LOG" 2>&1; then pass=$((pass+1)); say "PASS  $name"; else fail=$((fail+1)); say "FAIL  $name"; fi }
mes() { curl -s -H 'MES-Version: 0.1' "$@" }
gaea() { GAEA_HOME=$H "$CLI" "$@" }
start() { H=$WORK/$1; P=$2; shift 2
  GAEA_HOME=$H "$GAEA" --headless --port $P --no-advertise --models-root "$MODELS" "$@" > "$H.out" 2>&1 &
  for _ in {1..50}; do [[ -S $H/operator.sock ]] && return; sleep 0.2; done; say "Gaea didn't start" }
stop() { pkill -TERM -f "$GAEA --headless --port $P"; for _ in {1..100}; do pgrep -f "$GAEA --headless --port $P" > /dev/null || break; sleep 0.2; done }
add() { gaea plugins add "$@" | head -1 | tee -a "$LOG" }
upload() { mes -X POST "http://127.0.0.1:$P/mes/v0/uploads" -H 'Content-Type: image/png' --data-binary @$1 | python3 -c "import json,sys; print(json.load(sys.stdin)['upload_id'])" }
job() {
  local id j; id=$(mes -X POST "http://127.0.0.1:$P/mes/v0/jobs" -H 'Content-Type: application/json' -d "$1" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))')
  [[ -z $id ]] && { print -r -- '{"outcome":"refused"}' > "$2"; return }
  for _ in {1..120}; do
    j=$(mes "http://127.0.0.1:$P/mes/v0/jobs/$id?wait=10")
    print -r -- "$j" | python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["state"] in ("holding","purged") else 1)' && break
  done
  print -r -- "$j" > "$2"
  say "      ${2:t:r}: $(python3 - "$2" <<'PYEOF'
import json, sys
j = json.load(open(sys.argv[1])); p = (j.get('result') or {}).get('provenance') or {}
ref = lambda m: '%s quant=%s port=%s' % (m.get('id'), m.get('quant'), m.get('port_license'))
print(j.get('outcome'), '| model', ref(p.get('model', {})), '| substituted_for', p.get('substituted_for'),
      '| helpers', [ref(h) + ' role=' + h.get('role', '?') for h in p.get('helpers', [])], '| seed', p.get('seed'),
      '| warnings', [w['code'] for w in j.get('warnings', [])], (j.get('error') or {}).get('message', '')[:160])
PYEOF
)"
}
# prov <file> <python over j, p, m>: the job, its provenance and provenance.model
prov() { python3 -c "
import json
j = json.load(open('$1')); assert j['outcome'] == 'succeeded', j.get('error')
p = j['result']['provenance']; m = p['model']; W = [w['code'] for w in j.get('warnings', [])]
PORT = json.load(open('$OUT/ports.json'))
$2" }
# The two shapes a prompted extend can take (see the header).
PAINTED_OR_FELL_BACK="
lama = [h for h in p.get('helpers', []) if h['id'] == 'lama-inpaint']
if m['id'] == 'klein-4b':
    assert 'substituted_for' not in p and 'model_fallback' not in W, (p, W)
    assert m.get('quant') == 'bf16' and m.get('port_license') == PORT['klein-4b'], m
    assert len(lama) == 1 and lama[0]['role'] == 'seam', p.get('helpers')
    assert lama[0].get('quant') == 'fp16' and lama[0].get('port_license') == PORT['lama-inpaint'], lama
    assert lama[0]['license']['spdx'] and lama[0].get('revision'), lama
    print('painted by klein-4b; lama-inpaint is the seam helper:', lama[0])
else:
    assert m['id'] == 'lama-inpaint' and m.get('quant') == 'fp16' and m.get('port_license') == PORT['lama-inpaint'], m
    s = p.get('substituted_for'); assert s and s['id'] == 'klein-4b' and 'license' not in s, s
    assert 'model_fallback' in W and 'prompt_ignored' not in W, W
    assert 'seed' not in p, p.get('seed')
    assert j['plan']['model']['id'] == 'klein-4b' and j['plan']['model']['license']['spdx'], j['plan']['model']
    print('a fallback: lama-inpaint produced it, substituted for', s)
"

say "# What ran, in a result (AB-T-0729, AB-A-0357, AB-A-0358) $(date -u +%FT%TZ): Gaea $("$GAEA" --version 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])'), plugins from GitHub"
say "host: $(sysctl -n hw.model) $(sysctl -n machdep.cpu.brand_string), $(( $(sysctl -n hw.memsize) / 1073741824 )) GB, macOS $(sw_vers -productVersion)"
python3 - "$WORK" <<'PYEOF'
import struct, sys, zlib
def png(path, w, h, px):
    raw = b''.join(b'\x00' + bytes(v for x in range(w) for v in px(x, y)) for y in range(h))
    def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))
w, h = 768, 512
png(sys.argv[1] + '/image.png', w, h, lambda x, y: (30, 30, 40) if (x - 390) ** 2 + (y - 260) ** 2 < 3600 else (60 + x * 120 // w, 110 + y * 90 // h, 150 + (x + y) * 60 // (w + h)))
png(sys.argv[1] + '/mask.png', w, h, lambda x, y: (255, 255, 255) if 300 <= x <= 480 and 170 <= y <= 350 else (0, 0, 0))
PYEOF
FILL() { print -r -- '{"operation":"image.fill","inputs":{"image":{"upload":"'$1'"},"mask":{"upload":"'$2'"}'$3'},"params":{"seed":3}}' }
EXT() { print -r -- '{"operation":"image.extend","inputs":{"image":{"upload":"'$1'"},"prompt":"'$2'"},"params":{"canvas":{'$3'},"seed":3}}' }

say "## A. The default budget"
start a 17705
add $ORG/gaea-plugin-flux2-klein; add $ORG/gaea-plugin-forge
# What each plugin's manifest says its port's licence is: the yardstick for every port_license below.
python3 - "$H" > "$OUT/ports.json" <<'PYEOF'
import glob, json, sys
ports = {}
for f in glob.glob(sys.argv[1] + '/Plugins/*/*/*.gaeaplugin/Contents/Resources/manifest.json'):
    for m in json.load(open(f))['models']: ports[m['id']] = m['package']['license']['portCodeLicense']['identifier']
print(json.dumps(ports))
PYEOF
say "      the manifests' port licences: klein-4b $(python3 -c "import json; p=json.load(open('$OUT/ports.json')); print(p['klein-4b'], '| lama-inpaint', p['lama-inpaint'])")"
mes "http://127.0.0.1:$P/mes/v0/operations" > "$OUT/a-operations.json"
check "A: every offer of fill, extend, edit and generate carries its plugin's port_license" python3 -c "
import json
PORT = json.load(open('$OUT/ports.json')); n = 0
for o in json.load(open('$OUT/a-operations.json'))['operations']:
    if o['operation'] in ('image.fill', 'image.extend', 'image.edit', 'image.generate'):
        for m in o['models']: assert m.get('port_license') == PORT[m['id']], (o['operation'], m['id'], m.get('port_license')); n += 1
assert n >= 8, n; print(n, 'offers')"
I=$(upload $WORK/image.png); M=$(upload $WORK/mask.png)
job "$(FILL $I $M ',"prompt":"a bright red apple"')" "$OUT/a-fill.json"
check "A: a Fill with a prompt says klein-4b ran at bf16, with the port's licence" prov "$OUT/a-fill.json" "
assert (m['id'], m.get('quant'), m.get('port_license')) == ('klein-4b', 'bf16', PORT['klein-4b']), m
assert 'helpers' not in p and 'substituted_for' not in p and p.get('seed') == 3, p
assert j['plan']['model'].get('port_license') == PORT['klein-4b'], j['plan']['model']"
I=$(upload $WORK/image.png); M=$(upload $WORK/mask.png)
job "$(FILL $I $M '')" "$OUT/a-fill-noprompt.json"
check "A: a Fill with no prompt says lama-inpaint ran at fp16, with its port's licence" prov "$OUT/a-fill-noprompt.json" "
assert (m['id'], m.get('quant'), m.get('port_license')) == ('lama-inpaint', 'fp16', PORT['lama-inpaint']), m"
I=$(upload $WORK/image.png)
job "$(EXT $I 'more of the wall' '"left":0,"top":0,"right":256,"bottom":0')" "$OUT/a-extend-right.json"
check "A: an Extend to the right with a prompt says who painted it, and who bridged the seam or took over" prov "$OUT/a-extend-right.json" "$PAINTED_OR_FELL_BACK"
I=$(upload $WORK/image.png)
job "$(EXT $I 'more of the wall' '"left":128,"top":128,"right":128,"bottom":128')" "$OUT/a-extend-all.json"
check "A: an Extend on four sides with a prompt says the same" prov "$OUT/a-extend-all.json" "$PAINTED_OR_FELL_BACK"
check "A: no check above read an x-gaea key, and the worker's lane is still there for x-gaea.lane" python3 -c "
import json; w = json.load(open('$OUT/a-fill.json'))['result']['effective']['model_params']['x-gaea.worker']; assert w['lane'] == 'bf16', w"
stop

say "## B. A 24 GB budget"
start b 17706 --budget-bytes 24000000000
add $ORG/gaea-plugin-flux2-klein; add $ORG/gaea-plugin-forge
I=$(upload $WORK/image.png); M=$(upload $WORK/mask.png)
job "$(FILL $I $M ',"prompt":"a bright red apple"')" "$OUT/b-fill.json"
check "B: the same Fill says klein-4b ran at int8, the lane that fits" prov "$OUT/b-fill.json" "
assert (m['id'], m.get('quant'), m.get('port_license')) == ('klein-4b', 'int8', PORT['klein-4b']) and 'lane_fallback' in W, (m, W)"
stop

say ""
say "$pass passed, $fail failed"
rm -rf "$WORK"
(( fail == 0 ))
