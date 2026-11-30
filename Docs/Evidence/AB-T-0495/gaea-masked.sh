#!/bin/zsh
# gaea-plugin-fibo2's masked edit through a real Gaea 1.11.0 (AB-A-0353): image.fill and image.extend naming a Fibo
# model, on a headless Gaea with its own home and port. After tools/acceptance-fibo-enhance.sh and
# tools/acceptance-fill-offers.sh in gaea-mes-media-server.
#
#   gaea-masked.sh <short-work-dir> <evidence-dir>
#
# FROM=standin (default) serves ../gaea-plugin-fibo2/dist through tools/release-standin.py; FROM=github takes the
# published release. MODELS_UNDER_TEST (default "fibo-2-edit-turbo"). ENHANCE=yes also asks prompt-enhance what it
# would make of the fill's prompt as an edit instruction for fibo-2-dev.
set -uo pipefail
SPEC=/Volumes/Satechi/Development/gaea-mes-media-server
WORK=${1:?work dir}; OUT=${2:?evidence dir}
APP=${APP:-/Applications/Gaea.app}
GAEA="$APP/Contents/MacOS/Gaea"; CLI="$APP/Contents/Helpers/gaea"
DIST=${DIST:-/Volumes/Satechi/Development/gaea-plugin-fibo2/dist}
MODELS=${MODELS:-/Volumes/DEV_VOL1/Models}
PY=${PY:-/Volumes/DEV_VOL1/flow-upscaler-eval/.venv/bin/python}
REL=${REL:-${0:A:h}/rel}
PICTURE=${PICTURE:?a picture}; MASK=${MASK:?its mask}
PROMPT=${PROMPT:-a small red bird}
UNDER_TEST=(${=MODELS_UNDER_TEST:-fibo-2-edit-turbo})
ORG=https://github.com/xocialize-code
SPDX=CC-BY-NC-4.0
P=${PORT:-17761}
mkdir -p "$OUT"; rm -rf "$WORK"; mkdir -p "$WORK"
LOG="$OUT/acceptance.log"; : > "$LOG"
pass=0; fail=0
say() { print -r -- "$*" | tee -a "$LOG" }
check() { local name=$1; shift; if "$@" >> "$LOG" 2>&1; then pass=$((pass+1)); say "PASS  $name"; else fail=$((fail+1)); say "FAIL  $name"; fi }
mes() { curl -s -H 'MES-Version: 0.1' "$@" }
py() { python3 -c "$1" }
H=$WORK/home
start() { GAEA_HOME=$H "$GAEA" --headless --port $P --no-advertise --models-root "$MODELS" > "$H.out" 2>&1 &
  for _ in {1..50}; do [[ -S $H/operator.sock ]] && return; sleep 0.2; done; say "Gaea didn't start:"; cat "$H.out" >> "$LOG" }
stop() { pkill -TERM -f "$GAEA --headless --port $P"; for _ in {1..100}; do pgrep -f "$GAEA --headless --port $P" > /dev/null || break; sleep 0.2; done }
add() { GAEA_HOME=$H "$CLI" plugins add "$@" 2>&1 | tail -1 | tee -a "$LOG" }
upload() { mes -X POST "http://127.0.0.1:$P/mes/v0/uploads" -H 'Content-Type: image/png' --data-binary @$1 | py "import json,sys; print(json.load(sys.stdin)['upload_id'])" }
job() { # body, out json
  local id j; id=$(mes -X POST "http://127.0.0.1:$P/mes/v0/jobs" -H 'Content-Type: application/json' -d "$1" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))')
  print -r -- "$1" > "${2%.json}.body.json"
  [[ -z $id ]] && { mes -X POST "http://127.0.0.1:$P/mes/v0/jobs" -H 'Content-Type: application/json' -d "$1" > "$2"; say "      ${2:t:r}: refused: $(cat $2 | head -c 300)"; return }
  for _ in {1..240}; do
    j=$(mes "http://127.0.0.1:$P/mes/v0/jobs/$id?wait=10")
    print -r -- "$j" | python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["state"] in ("holding","purged") else 1)' && break
  done
  print -r -- "$j" > "$2"
  if [[ $(py "import json; print(json.load(open('$2')).get('outcome'))") == succeeded ]]; then
    mes -o "${2%.json}.png" "http://127.0.0.1:$P$(py "import json; print(json.load(open('$2'))['result']['outputs'][0]['href'])")"
  fi
  say "      ${2:t:r}: $(py "
import json; j=json.load(open('$2')); r=j.get('result') or {}; e=r.get('effective') or {}
print(j.get('outcome'), 'model', (r.get('provenance') or {}).get('model',{}).get('id'), 'warnings', [w['code'] for w in j.get('warnings', [])], 'model_params', json.dumps(e.get('model_params')), 'size', e.get('size'), (j.get('error') or {}).get('message','')[:300])")"
}
# What every masked job must say: it ran on the named model through the mask, first time, with no fallback.
ran_masked() { py "
import json; j = json.load(open('$1')); assert j['outcome'] == 'succeeded', (j['outcome'], j.get('error'))
r = j['result']; codes = [w['code'] for w in j.get('warnings', [])]; mp = (r['effective'].get('model_params') or {})
print(r['provenance']['model'], codes, mp)
assert r['provenance']['model']['id'] == '$2', r['provenance']['model']
assert 'model_fallback' not in codes, codes
assert mp.get('masked_edit') is True, mp
assert not mp.get('rejected') and not mp.get('fallback'), mp" }

say "# gaea-plugin-fibo2 masked edit through Gaea (AB-A-0353) $(date -u +%FT%TZ): Gaea $(defaults read "${APP:A}/Contents/Info" CFBundleShortVersionString 2>/dev/null) at $APP, Fibo plugin from ${FROM:-standin}"
say "host: $(sysctl -n hw.model) $(sysctl -n machdep.cpu.brand_string), $(( $(sysctl -n hw.memsize) / 1073741824 )) GB, macOS $(sw_vers -productVersion)"
say "picture $(sips -g pixelWidth -g pixelHeight $PICTURE | awk '/pixel/{printf "%s ", $2}'), prompt: $PROMPT"
unset GAEA_GITHUB_TOKEN GH_TOKEN GITHUB_TOKEN GAEA_GITHUB_API
if [[ ${FROM:-standin} == standin ]]; then
  # The unreleased Fibo bundle from dist, beside Forge's and the enhancer's published assets (REL, fetched with
  # `gh release download` and checked against their .sha256), all through the release stand-in.
  VERSION=$(py "import json; print(json.load(open('$DIST/manifest.json'))['version'])")
  mkdir -p "$WORK/standin"; cp -R "$REL/xocialize-code" "$WORK/standin/"
  R=$WORK/standin/xocialize-code/gaea-plugin-fibo2/v$VERSION; mkdir -p "$R"
  cp "$DIST/fibo2-$VERSION.gaeaplugin.zip" "$DIST/fibo2-$VERSION.gaeaplugin.zip.sha256" "$DIST/manifest.json" "$R/"
  python3 $SPEC/tools/release-standin.py "$WORK/standin" --port $((P + 1000)) > "$WORK/standin.out" 2>&1 &
  STANDIN=$!; sleep 1
  export GAEA_GITHUB_API=http://127.0.0.1:$((P + 1000))
else
  export GAEA_GITHUB_TOKEN=$(gh auth token)
fi
start
export GAEA_HOME=$H
check "add the Forge pack (LaMa: extend's seam, and the fallback that must not happen)" zsh -c "$CLI plugins add $ORG/gaea-plugin-forge | tee -a '$LOG' | grep -q Installed"
[[ ${ENHANCE:-no} == yes ]] && check "add the prompt enhancer" zsh -c "$CLI plugins add $ORG/gaea-plugin-prompt-enhance | tee -a '$LOG' | grep -q Installed"
check "add Fibo 2.0 by repo URL" zsh -c "$CLI plugins add $ORG/gaea-plugin-fibo2 | tee -a '$LOG' | grep -q Installed"
$CLI plugins > "$OUT/plugins.txt" 2>&1; cat "$OUT/plugins.txt" >> "$LOG"
[[ ${FROM:-standin} == standin ]] && say "      Fibo zip sha256: $(shasum -a 256 $DIST/fibo2-*.gaeaplugin.zip 2>/dev/null | cut -d' ' -f1) (local dist, signed, not notarized)"
for m in fibo-2-edit-turbo fibo-2-dev; do $CLI models enable $m >> "$LOG" 2>&1; [[ -n ${LANE:-} ]] && $CLI models lane $m $LANE >> "$LOG" 2>&1; done
say "      lane: ${LANE:-the default (bf16)}"
$CLI models > "$OUT/models.txt" 2>&1
mes "http://127.0.0.1:$P/mes/v0/operations" > "$OUT/operations.json"
models_of() { py "import json; d={o['operation']: o for o in json.load(open('$OUT/operations.json'))['operations']}; print(' '.join(sorted(m['id'] for m in d.get('$1', {}).get('models', []))) or '-')" }
say "      fill: $(models_of image.fill); extend: $(models_of image.extend); erase: $(models_of image.erase); edit: $(models_of image.edit)"
check "image.fill and image.extend offer both Fibo models; image.erase offers neither" py "
f='$(models_of image.fill)'.split(); x='$(models_of image.extend)'.split(); e='$(models_of image.erase)'.split()
for m in ('fibo-2-edit-turbo', 'fibo-2-dev'): assert m in f and m in x and m not in e, (m, f, x, e)"

if [[ ${ENHANCE:-no} == yes ]]; then
  print -r -- '{"operation":"image.enhance_prompt","inputs":{"prompt":"'$PROMPT'"},"params":{"target_operation":"image.edit","target_model":"fibo-2-dev","seed":42}}' > "$OUT/body-rewrite.json"
  job "$(cat $OUT/body-rewrite.json)" "$OUT/rewrite.json"
  say "      the enhancer's rewrite of the fill prompt as an edit instruction: $(py "import json; j=json.load(open('$OUT/rewrite.json')); print(json.dumps((j.get('result') or {}).get('outputs', [{}])[0].get('value')) if j.get('outcome') == 'succeeded' else j.get('error'))")"
fi

for MODEL in $UNDER_TEST; do
  I=$(upload $PICTURE); K=$(upload $MASK)
  job '{"operation":"image.fill","model":"'$MODEL'","inputs":{"image":{"upload":"'$I'"},"mask":{"upload":"'$K'"},"prompt":"'$PROMPT'"},"params":{"seed":3},"policy":{"accepted":["'$SPDX'"]}}' "$OUT/fill-$MODEL.json"
  check "$MODEL fill with a prompt: ran on $MODEL through its mask, first attempt, no fallback" ran_masked "$OUT/fill-$MODEL.json" $MODEL
  check "$MODEL fill with a prompt: the picture's size, only the masked area changed" $PY -c "
import numpy as np; from PIL import Image
a = np.asarray(Image.open('$PICTURE').convert('RGB')).astype(int); im = Image.open('$OUT/fill-$MODEL.png').convert('RGB'); b = np.asarray(im).astype(int)
assert im.size == Image.open('$PICTURE').size, im.size
m = np.asarray(Image.open('$MASK').convert('L')) > 127; d = np.abs(a - b).max(-1)
print(im.size, 'outside max', d[~m].max(), 'inside mean', d[m].mean()); assert d[~m].max() <= 2 and d[m].mean() > 5"
  I=$(upload $PICTURE); K=$(upload $MASK)
  job '{"operation":"image.fill","model":"'$MODEL'","inputs":{"image":{"upload":"'$I'"},"mask":{"upload":"'$K'"}},"params":{"seed":3},"policy":{"accepted":["'$SPDX'"]}}' "$OUT/fill-noprompt-$MODEL.json"
  check "$MODEL fill with no prompt: ran on $MODEL through its mask, first attempt, no fallback" ran_masked "$OUT/fill-noprompt-$MODEL.json" $MODEL
  I=$(upload $PICTURE)
  job '{"operation":"image.extend","model":"'$MODEL'","inputs":{"image":{"upload":"'$I'"}},"params":{"canvas":{"left":0,"top":0,"right":300,"bottom":0},"seed":3},"policy":{"accepted":["'$SPDX'"]}}' "$OUT/extend-$MODEL.json"
  check "$MODEL extend: ran on $MODEL through its mask, first attempt, no fallback" ran_masked "$OUT/extend-$MODEL.json" $MODEL
  check "$MODEL extend: 300 px wider, the original's pixels kept, the new side drawn" $PY -c "
import numpy as np; from PIL import Image
src = Image.open('$PICTURE').convert('RGB'); a = np.asarray(src).astype(int); im = Image.open('$OUT/extend-$MODEL.png').convert('RGB'); b = np.asarray(im).astype(int)
w, h = src.size; assert im.size == (w + 300, h), im.size
kept = np.abs(a[:, :w - 70] - b[:, :w - 70]).max(); new = b[:, w + 20:]
print(im.size, 'kept max diff', kept, 'new side mean', new.mean(), 'std', new.std(), 'edge column mean', a[:, -1].mean()); assert kept <= 2 and new.std() > 3"
done
I=$(upload $PICTURE)
job '{"operation":"image.edit","model":"fibo-2-edit-turbo","inputs":{"images":[{"upload":"'$I'"}],"instruction":"make it night"},"params":{"seed":3},"policy":{"accepted":["'$SPDX'"]}}' "$OUT/edit-plain.json"
check "an image.edit with no mask is still an ordinary edit (no masked_edit in what ran)" py "
import json; j = json.load(open('$OUT/edit-plain.json')); assert j['outcome'] == 'succeeded', j.get('error')
mp = j['result']['effective'].get('model_params') or {}; print(mp, j['result']['effective'].get('size')); assert not mp.get('masked_edit')"
$CLI ledger > "$OUT/ledger.txt" 2>&1
stop
mkdir -p "$OUT/sessions"; cp $H/Logs/sessions/*.gpp "$OUT/sessions/" 2>/dev/null
for s in $OUT/sessions/*.gpp; do check "transcript $(basename $s) passes validate.py" python3 $SPEC/tools/validate.py --transcript "$s"; done
grep -h '"operation":"image.edit"' $OUT/sessions/com.xocialize.gaea.fibo2-*.gpp | head -c 1500 >> "$LOG"
[[ -n ${STANDIN:-} ]] && kill $STANDIN 2>/dev/null
say "== $pass passed, $fail failed"
exit $(( fail > 0 ))
