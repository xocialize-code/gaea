#!/bin/zsh
# AB-A-0352: what a client that names no model gets from Gaea 1.11.0 with FLUX.2 Klein and the Forge pack (from GitHub)
# for prompted and unprompted fill and extend, a feathered mask, the quality tiers at one seed, sizes past LaMa's
# limit and past 1024², and a 24 GB and an 18 GB budget. Not an acceptance: it records what happens.
#   ab-a-0352-run.sh <short-work-dir> <evidence-dir>
set -uo pipefail
WORK=${1:?work dir}; OUT=${2:?evidence dir}
APP=${APP:-/Volumes/DEV_VOL1/Evidence/gaea-1.11.0/released/app/Gaea.app}
GAEA="$APP/Contents/MacOS/Gaea"; CLI="$APP/Contents/Helpers/gaea"
MODELS=${MODELS:-/Volumes/DEV_VOL1/Models}
PY=${PY:-/Volumes/DEV_VOL1/flow-upscaler-eval/.venv/bin/python}
ORG=https://github.com/xocialize-code
mkdir -p "$OUT"; rm -rf "$WORK"; mkdir -p "$WORK"
LOG="$OUT/run.log"; : > "$LOG"
say() { print -r -- "$*" | tee -a "$LOG" }
mes() { curl -s -H 'MES-Version: 0.1' "$@" }
py() { python3 -c "$1" }
H=$WORK/h; P=17691
start() { GAEA_HOME=$H "$GAEA" --headless --port $P --no-advertise --models-root "$MODELS" "$@" > "$H.out" 2>&1 &
          for _ in {1..80}; do [[ -S $H/operator.sock ]] && mes "http://127.0.0.1:$P/mes/v0/engine" > /dev/null && return; sleep 0.25; done; say "Gaea didn't start" }
stop() { pkill -TERM -f "$GAEA --headless --port $P"; for _ in {1..150}; do pgrep -f "$GAEA --headless --port $P" > /dev/null || break; sleep 0.2; done; rm -f $H/operator.sock }
add() { GAEA_HOME=$H "$CLI" plugins add "$@" | tail -1 | tee -a "$LOG" }
upload() { mes -X POST "http://127.0.0.1:$P/mes/v0/uploads" -H 'Content-Type: image/png' --data-binary @$1 | py "import json,sys; print(json.load(sys.stdin)['upload_id'])" }
# job <name> <json>: submits, waits, saves <name>.json (and .png), and prints the facts that matter.
job() {
  local name=$1 body=$2 id j t0=$(date +%s)
  j=$(mes -X POST "http://127.0.0.1:$P/mes/v0/jobs" -H 'Content-Type: application/json' -d "$body")
  id=$(print -r -- "$j" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))')
  if [[ -z $id ]]; then print -r -- "$j" > "$OUT/$name.json"; say "  $name: REFUSED at submit: $(print -r -- "$j" | python3 -c 'import json,sys; e=json.load(sys.stdin).get("error",{}); print(e.get("code"), e.get("reason",""), "|", e.get("message","")[:300])')"; return; fi
  for _ in {1..150}; do
    j=$(mes "http://127.0.0.1:$P/mes/v0/jobs/$id?wait=10")
    print -r -- "$j" | python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["state"] in ("holding","purged") else 1)' && break
  done
  print -r -- "$j" > "$OUT/$name.json"
  if [[ $(py "import json; print(json.load(open('$OUT/$name.json')).get('outcome'))") == succeeded ]]; then
    mes -o "$OUT/$name.png" "http://127.0.0.1:$P$(py "import json; print(json.load(open('$OUT/$name.json'))['result']['outputs'][0]['href'])")"
  fi
  say "  $name ($(( $(date +%s) - t0 )) s wall, GPU shared): $(python3 - "$OUT/$name.json" <<'PYEOF'
import json, sys
j = json.load(open(sys.argv[1])); r = j.get('result') or {}; e = r.get('effective') or {}; p = r.get('provenance') or {}
mp = e.get('model_params') or {}; w = mp.get('x-gaea.worker') or {}; we = w.get('effective') or {}
out = (r.get('outputs') or [{}])[0]
print(j.get('outcome'), '| model', (p.get('model') or {}).get('id'), '| lane', w.get('lane'), '| quality', e.get('quality'),
      '| prov.seed', p.get('seed'), '| eff.seed', e.get('seed'), '| out', out.get('width'), 'x', out.get('height'),
      '| worker size', we.get('size'), '| upscaled', we.get('x-klein.upscaled'), '| steps', mp.get('steps'),
      '| calls', w.get('calls'), '| fallback', mp.get('fallback'), '| rejected', mp.get('rejected'), '| retries', mp.get('retries'),
      '| seam', mp.get('seam'), '| variant', mp.get('variant'),
      '| helpers', [h.get('id') for h in p.get('helpers') or []], '| warnings', [(x['code'], x['message'][:140]) for x in j.get('warnings') or []],
      '| run_ms', (p.get('timings') or {}).get('run_ms'), '| error', (j.get('error') or {}).get('code'), (j.get('error') or {}).get('message', '')[:300])
PYEOF
)"
}
same() { if cmp -s "$OUT/$1.png" "$OUT/$2.png"; then say "  $1 and $2: the same bytes"; else say "  $1 and $2: different bytes ($($PY -c "
import numpy as np; from PIL import Image
a=np.asarray(Image.open('$OUT/$1.png').convert('RGB')).astype(int); b=np.asarray(Image.open('$OUT/$2.png').convert('RGB')).astype(int)
print('sizes', a.shape, b.shape, 'mean abs diff', round(float(np.abs(a-b).mean()),3) if a.shape==b.shape else 'n/a')"))"; fi }

say "# AB-A-0352 run $(date -u +%FT%TZ): Gaea $(defaults read "${APP:A}/Contents/Info" CFBundleShortVersionString), FLUX.2 Klein and Forge from GitHub, no model named in any job"
say "host: $(sysctl -n hw.model) $(sysctl -n machdep.cpu.brand_string), $(( $(sysctl -n hw.memsize) / 1073741824 )) GB, macOS $(sw_vers -productVersion)"

say "## A. Default budget"
start
add $ORG/gaea-plugin-flux2-klein
add $ORG/gaea-plugin-forge
GAEA_HOME=$H "$CLI" plugins | tee -a "$LOG"
mes "http://127.0.0.1:$P/mes/v0/operations" > "$OUT/ops.json"
python3 - "$OUT/ops.json" <<'PYEOF' | tee -a "$LOG"
import json, sys
for o in json.load(open(sys.argv[1]))['operations']:
    if o['operation'] in ('image.generate', 'image.edit', 'image.fill', 'image.extend', 'image.erase'):
        print(' ', o['operation'], 'limits', o.get('limits'), 'params', sorted((o.get('params') or {}).get('properties', {})),
              'inputs', [(i.get('name'), i.get('required')) for i in o.get('inputs', [])])
        for m in o['models']: print('     ', m['id'], 'DEFAULT' if m.get('default') else '', m.get('quality_tiers'), 'named-only' if m.get('named_only') else '', 'limits', m.get('limits'))
PYEOF

say "### generate"
job gen-draft '{"operation":"image.generate","inputs":{"prompt":"a photo of a wooden kitchen table by a window, a bowl of oranges on it, morning light"},"params":{"quality":"draft","seed":11,"size":{"width":1024,"height":768}}}'
job gen-default '{"operation":"image.generate","inputs":{"prompt":"a photo of a wooden kitchen table by a window, a bowl of oranges on it, morning light"},"params":{"seed":11,"size":{"width":1024,"height":768}}}'
[[ -f $OUT/gen-draft.png ]] || { say "no picture to work on"; stop; exit 1 }

# The picture, a feathered mask over its centre (an ellipse blurred 24 px: black outside, white core, grey between),
# and larger copies of both.
$PY - "$OUT" "$WORK" <<'PYEOF' | tee -a "$LOG"
import sys, numpy as np
from PIL import Image, ImageDraw, ImageFilter
out, work = sys.argv[1], sys.argv[2]
im = Image.open(out + '/gen-draft.png').convert('RGB'); im.save(work + '/p.png')
w, h = im.size
m = Image.new('L', (w, h), 0); ImageDraw.Draw(m).ellipse([w//2 - 150, h//2 - 110, w//2 + 150, h//2 + 110], fill=255)
m = m.filter(ImageFilter.GaussianBlur(24)); a = np.asarray(m).copy(); a[a < 3] = 0; m = Image.fromarray(a); m.save(work + '/m.png')
print('  mask: black', int((a == 0).sum()), 'grey', int(((a > 0) & (a < 255)).sum()), 'white', int((a == 255).sum()))
for name, (W, H) in {'2k': (2048, 1536), 'lama': (2400, 1800)}.items():
    im.resize((W, H), Image.LANCZOS).save(work + f'/p-{name}.png'); m.resize((W, H), Image.LANCZOS).save(work + f'/m-{name}.png')
PYEOF
cp $WORK/p.png $WORK/m.png "$OUT/"
FILL() { print -r -- '{"operation":"image.fill","inputs":{"image":{"upload":"'$(upload $WORK/${3:-p}.png)'"},"mask":{"upload":"'$(upload $WORK/${4:-m}.png)'"}'$1'},"params":{'$2'}}' }
PROMPT=',"prompt":"a small potted cactus in a terracotta pot"'

say "### fill, feathered mask"
job fill-prompt "$(FILL $PROMPT '"seed":3')"
job fill-draft "$(FILL $PROMPT '"seed":3,"quality":"draft"')"
job fill-best "$(FILL $PROMPT '"seed":3,"quality":"best"')"
same fill-prompt fill-draft; same fill-prompt fill-best
job fill-noprompt "$(FILL '' '"seed":3')"
$PY - "$OUT" "$WORK" <<'PYEOF' | tee -a "$LOG"
import sys, numpy as np
from PIL import Image
out, work = sys.argv[1], sys.argv[2]
a = np.asarray(Image.open(work + '/p.png').convert('RGB')).astype(int); m = np.asarray(Image.open(work + '/m.png').convert('L'))
for n in ('fill-prompt', 'fill-noprompt'):
    try: b = np.asarray(Image.open(out + f'/{n}.png').convert('RGB')).astype(int)
    except Exception as e: print(' ', n, 'no picture', e); continue
    d = np.abs(a - b).max(-1)
    bands = [(0, 0), (1, 63), (64, 127), (128, 191), (192, 254), (255, 255)]
    print(' ', n, 'size', b.shape[1], 'x', b.shape[0], '| mean abs change by mask level:',
          ', '.join(f'{lo}-{hi}: {d[(m >= lo) & (m <= hi)].mean():.2f} (max {d[(m >= lo) & (m <= hi)].max()})' for lo, hi in bands))
PYEOF

say "### sizes"
job fill-2k "$(FILL $PROMPT '"seed":3' p-2k m-2k)"
job fill-lama-4.3mp "$(FILL '' '"seed":3' p-lama m-lama)"

say "### extend"
EXT() { print -r -- '{"operation":"image.extend","inputs":{"image":{"upload":"'$(upload $WORK/p.png)'"}'$1'},"params":{"canvas":{'$2'},"seed":3}}' }
job extend-prompt-right "$(EXT ',"prompt":"more of the kitchen, a wooden chair"' '"left":0,"top":0,"right":256,"bottom":0')"
job extend-prompt-all "$(EXT ',"prompt":"more of the kitchen"' '"left":128,"top":128,"right":128,"bottom":128')"
job extend-noprompt-right "$(EXT '' '"left":0,"top":0,"right":256,"bottom":0')"
$PY - "$OUT" "$WORK" <<'PYEOF' | tee -a "$LOG"
import sys, numpy as np
from PIL import Image
out, work = sys.argv[1], sys.argv[2]
a = np.asarray(Image.open(work + '/p.png').convert('RGB')).astype(int); h, w = a.shape[:2]
for n, (l, t) in {'extend-prompt-right': (0, 0), 'extend-prompt-all': (128, 128), 'extend-noprompt-right': (0, 0)}.items():
    try: b = np.asarray(Image.open(out + f'/{n}.png').convert('RGB')).astype(int)
    except Exception as e: print(' ', n, 'no picture', e); continue
    print(' ', n, 'size', b.shape[1], 'x', b.shape[0], '| the original inside it: max difference', int(np.abs(b[t:t + h, l:l + w] - a).max()))
PYEOF
GAEA_HOME=$H "$CLI" status | grep -E 'Workers|Memory' | tee -a "$LOG"
stop

for GB in 24 18; do
  say "## B. Budget $GB GB (three quarters of a $(( GB * 4 / 3 )) GB Mac)"
  start --budget-bytes $(( GB * 1000000000 ))
  job b$GB-gen-draft '{"operation":"image.generate","inputs":{"prompt":"a red bicycle against a brick wall"},"params":{"quality":"draft","seed":5}}'
  job b$GB-fill-prompt "$(FILL $PROMPT '"seed":3')"
  job b$GB-extend-prompt "$(EXT ',"prompt":"more of the kitchen, a wooden chair"' '"left":0,"top":0,"right":256,"bottom":0')"
  GAEA_HOME=$H "$CLI" status | grep -E 'Workers|Memory' | tee -a "$LOG"
  stop
done
mkdir -p "$OUT/sessions"; cp $H/Logs/sessions/*.gpp "$OUT/sessions/" 2>/dev/null
say "done $(date -u +%FT%TZ)"
