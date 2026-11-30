#!/bin/zsh
# AB-T-0731's acceptance on this Mac (G-33, Gaea 1.12.0): the starter set from the command line, through the app under
# test and the two plugins' releases on GitHub.
#
#   A. An empty server on an empty models root: `gaea starter` offers FLUX.2 Klein and the Forge pack and installs
#      nothing; `gaea starter add --no-weights` installs both and downloads no weights; `gaea plugins fetch` downloads
#      LaMa and loads nothing; a plugin that isn't in the set is refused.
#   B. A models root that has the set's weights: `gaea starter add` installs both and has nothing to download; a Fill
#      with a prompt and a draft Generate, neither naming a model, run on Klein.
#   C. A 24 GB budget (three quarters of a 32 GB Mac): Klein is offered on its int8 lane.
#   D. An 18 GB budget (three quarters of a 24 GB Mac): the set is Forge alone and says what Klein needs; adding Klein
#      by id is refused; a Fill with a prompt runs on LaMa and warns `prompt_ignored`.
#
# Not here: the Get Started window, the `gaea://starter` link and a second copy of Gaea (tools/acceptance-starter-vm.sh,
# in a clean VM); the team pin (TrustTests.aPinnedAddTakesOnlyItsTeam, on a stand-in release); a volume without the room
# (StarterTests).
#
#   tools/acceptance-starter.sh <short-work-dir> <evidence-dir>
#
# Needs APP (default dist/Gaea.app, 1.12.0 or later; or GAEA and CLI, the two binaries), GAEA_GITHUB_TOKEN, MODELS (a
# models root with Klein 4B, its one-step model and LaMa: `gaea starter add` fills one), and SCRATCH, an empty folder
# for A's download. B runs two jobs on the GPU.
set -uo pipefail
cd "${0:A:h}/.."
WORK=${1:?work dir}; OUT=${2:?evidence dir}
APP=${APP:-dist/Gaea.app}
GAEA=${GAEA:-$APP/Contents/MacOS/Gaea}; CLI=${CLI:-$APP/Contents/Helpers/gaea}
MODELS=${MODELS:?a models root with the weights of the set}
SCRATCH=${SCRATCH:?an empty folder for the download check}
KLEIN=com.xocialize.gaea.flux2-klein; FORGE=com.xocialize.gaea.forge
mkdir -p "$OUT"; rm -rf "$WORK"; mkdir -p "$WORK" "$SCRATCH"
[[ -z "$(ls -A "$SCRATCH")" ]] || { print "SCRATCH ($SCRATCH) isn't empty"; exit 2 }
LOG="$OUT/acceptance.log"; : > "$LOG"
pass=0; fail=0
say() { print -r -- "$*" | tee -a "$LOG" }
check() { local name=$1; shift; if "$@" >> "$LOG" 2>&1; then pass=$((pass+1)); say "PASS  $name"; else fail=$((fail+1)); say "FAIL  $name"; fi }
mes() { curl -s -H 'MES-Version: 0.1' "$@" }
py() { python3 -c "$1" }
gaea() { GAEA_HOME=$H "$CLI" "$@" }
# start <name> <port> <models-root> [more arguments]
start() { H=$WORK/$1; P=$2; local root=$3; shift 3
  GAEA_HOME=$H "$GAEA" --headless --port $P --no-advertise --models-root "$root" "$@" > "$H.out" 2>&1 &
  for _ in {1..50}; do [[ -S $H/operator.sock ]] && return; sleep 0.2; done; say "Gaea didn't start" }
stop() { pkill -TERM -f "$GAEA --headless --port $P"; for _ in {1..100}; do pgrep -f "$GAEA --headless --port $P" > /dev/null || break; sleep 0.2; done }
upload() { mes -X POST "http://127.0.0.1:$P/mes/v0/uploads" -H 'Content-Type: image/png' --data-binary @$1 | py "import json,sys; print(json.load(sys.stdin)['upload_id'])" }
job() {
  local id j; id=$(mes -X POST "http://127.0.0.1:$P/mes/v0/jobs" -H 'Content-Type: application/json' -d "$1" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))')
  [[ -z $id ]] && { print -r -- '{"outcome":"refused"}' > "$2"; return }
  for _ in {1..120}; do
    j=$(mes "http://127.0.0.1:$P/mes/v0/jobs/$id?wait=10")
    print -r -- "$j" | python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["state"] in ("holding","purged") else 1)' && break
  done
  print -r -- "$j" > "$2"
  say "      ${2:t:r}: $(py "import json; j=json.load(open('$2')); r=j.get('result') or {}; print(j.get('outcome'), (r.get('provenance') or {}).get('model',{}).get('id'), [w['code'] for w in j.get('warnings', [])], (j.get('error') or {}).get('message','')[:200])")"
}
ran() { py "import json; j=json.load(open('$1')); assert j['outcome']=='succeeded', j.get('error'); m=j['result']['provenance']['model']['id']; assert m=='$2', m; w=[x['code'] for x in j.get('warnings',[])]; print(m, w)" }
preview() { gaea --json starter > "$OUT/$1.json"; gaea starter > "$OUT/$1.txt" }
pv() { py "import json; p=json.load(open('$OUT/$1.json')); P={x['id']: x for x in p['plugins']}; M={m['id']: m for x in p['plugins'] for m in x['models']}; $2" }

say "# The starter set (AB-T-0731, G-33) $(date -u +%FT%TZ): Gaea $("$GAEA" --version 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])'), plugins from GitHub"
say "host: $(sysctl -n hw.model) $(sysctl -n machdep.cpu.brand_string), $(( $(sysctl -n hw.memsize) / 1073741824 )) GB, macOS $(sw_vers -productVersion)"

# A picture and a mask for the fills: a lit gradient with a dark disc, and a box over the disc.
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
FILL() { print -r -- '{"operation":"image.fill","inputs":{"image":{"upload":"'$1'"},"mask":{"upload":"'$2'"},"prompt":"a bright red apple"},"params":{"seed":3}}' }

say "## A. An empty server on an empty models root"
start a 17695 "$SCRATCH"
preview a-empty
check "A: gaea starter offers both plugins, each to add, with its release and bundle size" pv a-empty "
assert [x['id'] for x in p['plugins']] == ['$KLEIN', '$FORGE'], p['plugins']
for x in p['plugins']: assert x.get('installedVersion') is None and x.get('problem') is None and x['version'] and x['bundleBytes'] > 1e6, x
print({x['id']: (x['version'], x['bundleBytes']) for x in p['plugins']})"
check "A: every set model fits the default budget on its default lane, with weights to download" pv a-empty "
assert {k: (m['lane'], m['fits'], m['present']) for k, m in M.items()} == {'klein-4b': ('bf16', True, False), 'klein-4b-rdm': ('bf16', True, False), 'lama-inpaint': ('fp16', True, False)}, M
assert p['freeBytes'] > 0 and p['modelsRoot'] == '$SCRATCH', p['modelsRoot']"
check "A: it says what an add downloads, and installs nothing" zsh -c "grep -q 'gaea starter add  installs what is to add and downloads 3[0-9]\.[0-9] GB' '$OUT/a-empty.txt' && [[ \"\$(GAEA_HOME=$H $CLI plugins)\" != *com.xocialize* ]]"
gaea starter add --no-weights > "$OUT/a-add.txt" 2>&1; cat "$OUT/a-add.txt" >> "$LOG"
check "A: gaea starter add --no-weights installs both plugins" zsh -c "GAEA_HOME=$H $CLI plugins | tee /dev/stderr | grep -E -c '^on  com\.xocialize\.gaea\.(flux2-klein|forge) ' | grep -qx 2"
check "A: and downloads no weights" zsh -c "[[ -z \"\$(ls -A '$SCRATCH')\" ]] && ! grep -q Downloading '$OUT/a-add.txt'"
gaea plugins fetch $FORGE lama-inpaint > "$OUT/a-fetch.txt" 2>&1; cat "$OUT/a-fetch.txt" >> "$LOG"
check "A: gaea plugins fetch downloads LaMa under the models root" zsh -c "grep -q 'lama-inpaint fp16: downloaded' '$OUT/a-fetch.txt' && ls -d '$SCRATCH'/models--mlx-community--LaMa-fp32"
gaea ledger > "$OUT/a-ledger.txt"; cat "$OUT/a-ledger.txt" >> "$LOG"
check "A: and loads nothing: no worker is charged a model" py "
import re; t=open('$OUT/a-ledger.txt').read(); c=[float(x) for x in re.findall(r'charged ([0-9.]+) GB lanes', t)]; assert c and max(c) < 0.5, t"
gaea plugins fetch $FORGE lama-inpaint > "$OUT/a-fetch-again.txt" 2>&1
check "A: a second fetch finds the weights there" grep -q "already there" "$OUT/a-fetch-again.txt"
preview a-added
check "A: the preview now says installed, LaMa's weights there, Klein's still to download" pv a-added "
assert all(x['installedVersion'] for x in p['plugins']), p['plugins']
assert (M['lama-inpaint']['present'], M['klein-4b']['present'], M['klein-4b-rdm']['present']) == (True, False, False), M"
gaea starter add com.example.other > "$OUT/a-other.txt" 2>&1
check "A: a plugin that isn't in the set is refused" grep -q "isn't in the starter set" "$OUT/a-other.txt"
stop

say "## B. A models root that has the set's weights"
start b 17696 "$MODELS"
gaea starter add > "$OUT/b-add.txt" 2>&1; cat "$OUT/b-add.txt" >> "$LOG"
check "B: gaea starter add installs both and has no weights to download" zsh -c "grep -c '^Installed ' '$OUT/b-add.txt' | grep -qx 2 && ! grep -q Downloading '$OUT/b-add.txt'"
preview b-added
check "B: the set is complete: nothing to add" grep -q "Nothing to add: the set is installed and its weights are there." "$OUT/b-added.txt"
I=$(upload $WORK/image.png); M=$(upload $WORK/mask.png)
job "$(FILL $I $M)" "$OUT/b-fill.json"
check "B: a Fill with a prompt, no model named, runs on klein-4b" ran "$OUT/b-fill.json" klein-4b
check "B:   and warns nothing about the prompt" py "import json; assert 'prompt_ignored' not in [w['code'] for w in json.load(open('$OUT/b-fill.json')).get('warnings', [])]"
job '{"operation":"image.generate","inputs":{"prompt":"a red bicycle against a brick wall"},"params":{"quality":"draft","seed":5}}' "$OUT/b-generate.json"
check "B: a draft Generate, no model named, runs on klein-4b-rdm" ran "$OUT/b-generate.json" klein-4b-rdm
stop

say "## C. A 24 GB budget (three quarters of a 32 GB Mac)"
start c 17697 "$MODELS" --budget-bytes 24000000000
preview c
check "C: Klein is offered on its int8 lane, 22.7 GB" pv c "
assert P['$KLEIN']['version'] and (M['klein-4b']['lane'], M['klein-4b']['fits'], M['klein-4b']['needBytes']) == ('int8', True, 22700000000), M['klein-4b']
assert p['budgetBytes'] == 24000000000"
stop

say "## D. An 18 GB budget (three quarters of a 24 GB Mac)"
start d 17698 "$MODELS" --budget-bytes 18000000000
preview d
check "D: the set says Klein isn't offered here, and what it needs" grep -q "FLUX.2 Klein  not offered here: it needs a budget of 20.5 GB" "$OUT/d.txt"
check "D: no Klein model fits; LaMa does" pv d "
assert (M['klein-4b']['fits'], M['klein-4b'].get('lane'), M['klein-4b-rdm']['fits'], M['lama-inpaint']['fits']) == (False, None, False, True), M"
gaea starter add > "$OUT/d-add.txt" 2>&1; cat "$OUT/d-add.txt" >> "$LOG"
check "D: gaea starter add installs Forge alone, and says why Klein is left out" zsh -c "grep -q \"FLUX.2 Klein isn't offered here: it needs a memory budget of 20.5 GB, and this server's is 18.0 GB\" '$OUT/d-add.txt' && GAEA_HOME=$H $CLI plugins | grep -c '^on  com.xocialize' | grep -qx 1 && GAEA_HOME=$H $CLI plugins | grep -q '$FORGE'"
gaea starter add $KLEIN > "$OUT/d-klein.txt" 2>&1; cat "$OUT/d-klein.txt" >> "$LOG"
check "D: adding Klein by id is refused, naming the budget it needs" zsh -c "grep -q 'needs a memory budget of 20.5 GB' '$OUT/d-klein.txt' && ! GAEA_HOME=$H $CLI plugins | grep -q '$KLEIN'"
I=$(upload $WORK/image.png); M=$(upload $WORK/mask.png)
job "$(FILL $I $M)" "$OUT/d-fill.json"
check "D: a Fill with a prompt runs on LaMa and warns prompt_ignored (the limit AB-A-0359 is for)" py "
import json; j=json.load(open('$OUT/d-fill.json')); assert j['outcome']=='succeeded' and j['result']['provenance']['model']['id']=='lama-inpaint', j; assert 'prompt_ignored' in [w['code'] for w in j['warnings']], j['warnings']"
stop

say ""
say "$pass passed, $fail failed"
rm -rf "$WORK"
(( fail == 0 ))
