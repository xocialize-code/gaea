#!/bin/zsh
# gaea-plugin-sensenova 0.3.0's acceptance (AB-A-0362): SenseNova-U1.6's 4-step tier, sensenova-u1.6-turbo
# (sensenova-u1-swift 0.8.0's u16Turbo8 / u16Turbo4), through Gaea from GitHub, beside the four U1.5 models it must
# leave alone. Built from tools/acceptance-tailsteer.sh's helpers.
#
#   1. gaea-plugin-flux2-klein and the plugin by repo URL. gaea models finds both U1.6 lanes' weights under the models
#      root; int8 is the default lane, int4 the other.
#   2. image.generate and image.edit offer sensenova-u1.6-turbo by name only and never as a default, Apache-2.0 with
#      U1.6's own terms page; the four U1.5 models are still offered, each named-only.
#   3. image.generate naming no model runs FLUX.2 Klein, not a SenseNova model.
#   4. U1.6 by name at 768², seed 42, on the default lane (int8) and on int4 (x-gaea.lane): four steps without CFG,
#      each pixel for pixel sensenova-inproc's on the same lane (Gaea re-encodes PNGs; the plugin's golden checks
#      bytes); the two lanes give different pictures, and int8 differs from sensenova-u1-fast's of the same prompt.
#   5. An edit of a photo (the first turn of mlx-image's cafe chain, PHOTO) by name on int8 and int4, at the photo's
#      size, each pixel for pixel sensenova-inproc's edit of the same photo on the same lane.
#   6. A negative prompt is reported ignored and think mode isn't run.
#   7. sensenova-u1-fast by name is still sensenova-inproc's picture.
#   8. Every recorded GPP session passes the validator.
#
#   tools/acceptance-sensenova-u16.sh <short-work-dir> <evidence-dir>
#
# Needs APP (default dist/Gaea.app, 1.10.0 or later), GAEA_GITHUB_TOKEN, ../gaea-plugin-sensenova with sensenova-inproc
# built (INPROC), MODELS (default /Volumes/DEV_VOL1/Models) with SenseNova-U1.6-8B-MoT-4step-{8bit,4bit},
# SenseNova-U1.5-8B-MoT-8step-v2-8bit and Klein 4B, and PY, a python with numpy and PIL. P sets the port (never the
# operator's 17630). V is the plugin release expected (default 0.3.0).
set -uo pipefail
cd "${0:A:h}/.."
WORK=${1:?work dir}; OUT=${2:?evidence dir}
APP=${APP:-dist/Gaea.app}
GAEA="$APP/Contents/MacOS/Gaea"; CLI="$APP/Contents/Helpers/gaea"
MODELS=${MODELS:-/Volumes/DEV_VOL1/Models}
SN=../gaea-plugin-sensenova
INPROC=${INPROC:-$SN/.build/out/Products/Release/sensenova-inproc}
PY=${PY:-/Volumes/DEV_VOL1/flow-upscaler-eval/.venv/bin/python}
PHOTO=${PHOTO:-../mlxengine-image/WIP/tailsteer-gate/tasks/cafe-20turn/inputs/0001-01.png}
PROMPT="a red fox sitting in a snowy forest at sunrise, photorealistic"
INSTRUCTION="Refill the cup with a latte featuring a simple leaf-shaped foam design. Keep all other details unchanged."
U16=sensenova-u1.6-turbo; FAST=sensenova-u1-fast
V=${V:-0.3.0}; P=${P:-17686}
[[ $P == 17630 ]] && { print -u2 "17630 is the operator's Gaea"; exit 2 }
mkdir -p "$OUT"; rm -rf "$WORK"; mkdir -p "$WORK"
LOG="$OUT/acceptance.log"; : > "$LOG"
pass=0; fail=0
say() { print -r -- "$*" | tee -a "$LOG" }
check() { local name=$1; shift; if "$@" >> "$LOG" 2>&1; then pass=$((pass+1)); say "PASS  $name"; else fail=$((fail+1)); say "FAIL  $name"; fi }
mes() { curl -s -H 'MES-Version: 0.1' "$@" }
py() { python3 -c "$1" }
upload() { mes -X POST "http://127.0.0.1:$P/mes/v0/uploads" -H 'Content-Type: image/png' --data-binary @$1 | py "import json,sys; print(json.load(sys.stdin)['upload_id'])" }
job() { # body file, out file
  local id j; id=$(mes -X POST "http://127.0.0.1:$P/mes/v0/jobs" -H 'Content-Type: application/json' --data-binary @$1 | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))')
  [[ -z $id ]] && { print -r -- '{"outcome":"refused"}' > "$2"; return }
  for _ in {1..360}; do
    j=$(mes "http://127.0.0.1:$P/mes/v0/jobs/$id?wait=10")
    print -r -- "$j" | python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["state"] in ("holding","purged") else 1)' && break
  done
  print -r -- "$j" > "$2"
}
run() { # name, body JSON
  print -r -- "$2" > "$OUT/body-$1.json"
  job "$OUT/body-$1.json" "$OUT/job-$1.json"
  if [[ $(py "import json; print(json.load(open('$OUT/job-$1.json')).get('outcome'))") == succeeded ]]; then
    mes -o "$OUT/$1.png" "http://127.0.0.1:$P$(py "import json; print(json.load(open('$OUT/job-$1.json'))['result']['outputs'][0]['href'])")"
  fi
  say "      $1: $(py "import json; j=json.load(open('$OUT/job-$1.json')); r=j.get('result') or {}; w=(r.get('effective') or {}).get('model_params',{}).get('x-gaea.worker',{}); print(j.get('outcome'), (r.get('provenance') or {}).get('model',{}).get('id'), w.get('lane'), w.get('seconds'), [x['code'] for x in j.get('warnings', [])], (j.get('error') or {}).get('message','')[:160])")"
}
body() { python3 - "$@" <<'PYEOF'
import json, sys
kind, model, text, params, ext, upload = (sys.argv[1:] + [''] * 6)[:6]
b = {"operation": "image." + kind, "params": json.loads(params or '{}')}
if model: b["model"] = model
if ext: b["extensions"] = json.loads(ext)
b["inputs"] = {"prompt": text} if kind == "generate" else {"images": [{"upload": upload}], "instruction": text}
print(json.dumps(b))
PYEOF
}
gen() { run $1 "$(body generate "$2" "$PROMPT" "$3" "${4:-}")" }                             # name, model, params, [extensions]
edit() { run $1 "$(body edit "$2" "$4" '{"seed":42}' "${5:-}" "$(upload $3)")" }            # name, model, image, instruction, [extensions]
samepx() { $PY -c "import sys, numpy as np; from PIL import Image
a, b = (np.asarray(Image.open(f).convert('RGB')) for f in sys.argv[1:3]); d = int((a != b).any(-1).sum()) if a.shape == b.shape else -1
print(a.shape, b.shape, 'differing pixels', d); assert d == 0" "$1" "$2" 2>/dev/null }
differ() { [[ -f $1 && -f $2 ]] && ! cmp -s "$1" "$2" }
dims() { sips -g pixelWidth -g pixelHeight $1 2>/dev/null | awk '/pixelWidth/{w=$2} /pixelHeight/{h=$2} END{print w "x" h}' }
ran() { # name, model, lane, steps, size: what the job reports it ran
  py "
import json; j=json.load(open('$OUT/job-$1.json')); w=j['result']['effective']['model_params']['x-gaea.worker']; e=w['effective']; print(w['lane'], e)
assert j['outcome']=='succeeded' and j['result']['provenance']['model']['id']=='$2' and w['lane']=='$3'
assert e['x-sensenova.steps']==$4 and 'x-sensenova.guidance' not in e and '%dx%d' % (e['size']['width'], e['size']['height'])=='$5'"
}
inproc() { # name, lane, inproc args…
  local name=$1 lane=$2; shift 2
  $INPROC --model $U16 --lane $lane --seed 42 --runs 1 --models-root "$MODELS" --out $OUT/inproc-$name.png "$@" > $OUT/inproc-$name.json 2>> $LOG
}

say "# SenseNova-U1.6 4-step acceptance $(date -u +%FT%TZ): Gaea $(defaults read "${APP:A}/Contents/Info" CFBundleShortVersionString 2>/dev/null), sensenova $V from GitHub"
say "host: $(sysctl -n hw.model) $(sysctl -n machdep.cpu.brand_string), $(( $(sysctl -n hw.memsize) / 1073741824 )) GB, macOS $(sw_vers -productVersion)"
H=$WORK/home
GAEA_HOME=$H "$GAEA" --headless --port $P --no-advertise --models-root "$MODELS" > "$H.out" 2>&1 &
for _ in {1..50}; do [[ -S $H/operator.sock ]] && break; sleep 0.2; done

# 1. Install.
check "add gaea-plugin-flux2-klein (the default image.generate) by repo URL" zsh -c "GAEA_HOME=$H $CLI plugins add https://github.com/xocialize-code/gaea-plugin-flux2-klein | tee $OUT/plugins-klein.txt | grep -q 'Installed'"
check "add sensenova $V by repo URL" zsh -c "GAEA_HOME=$H $CLI plugins add https://github.com/xocialize-code/gaea-plugin-sensenova | tee $OUT/plugins.txt | grep -q 'Installed .* $V'"
GAEA_HOME=$H "$CLI" models > "$OUT/models.txt"; sed 's/^/      /' "$OUT/models.txt" | tee -a "$LOG"
check "gaea models finds U1.6's weights under the models root" zsh -c "grep '$U16' $OUT/models.txt | grep -qv 'weights not under'"
check "U1.6 has two lanes, int8 and int4, and no bf16" zsh -c "grep '$U16' $OUT/models.txt | grep -q int8 && grep '$U16' $OUT/models.txt | grep -q int4 && ! grep '$U16' $OUT/models.txt | grep -q bf16"

# 2. The offers.
mes "http://127.0.0.1:$P/mes/v0/operations" > "$OUT/operations.json"
check "image.generate and image.edit offer U1.6 by name only and never as a default, Apache-2.0 with U1.6's terms page, beside the four U1.5 models" py "
import json; ops={o['operation']: o for o in json.load(open('$OUT/operations.json'))['operations']}
for op in ('image.generate', 'image.edit'):
    m={m['id']: m for m in ops[op]['models']}; t=m['$U16']; print(op, t)
    assert set(m) >= {'sensenova-u1', 'sensenova-u1-fast', 'sensenova-u1-fast-v1', 'sensenova-u1-tailsteer', '$U16'}
    assert all(x.get('named_only') is True and not x.get('default') for x in m.values() if x['id'].startswith('sensenova'))
    assert t['license']['spdx'] == 'Apache-2.0' and t['license']['terms_url'] == 'https://huggingface.co/sensenova/SenseNova-U1.6-8B-MoT'
    print(op, 'defaults:', [x['id'] for x in m.values() if x.get('default')])"

# 3. A request naming no model.
gen default "" '{"size":{"width":512,"height":512},"seed":42}'
check "image.generate naming no model runs FLUX.2 Klein, not a SenseNova model" py "
import json; j=json.load(open('$OUT/job-default.json')); m=j['result']['provenance']['model']['id']; print(m)
assert j['outcome']=='succeeded' and not m.startswith('sensenova') and 'klein' in m"

# 4. Generate by name on both lanes.
gen u16 $U16 '{"size":{"width":768,"height":768},"seed":42}'
check "U1.6 by name draws 768² in four steps without CFG on its default lane, int8" ran u16 $U16 int8 4 768x768
check "the picture is 768×768" test "$(dims $OUT/u16.png)" = 768x768
gen u16-int4 $U16 '{"size":{"width":768,"height":768},"seed":42}' '{"x-gaea.lane":"int4"}'
check "U1.6 by name on int4 (x-gaea.lane) draws 768² in four steps" ran u16-int4 $U16 int4 4 768x768
gen fast768 $FAST '{"size":{"width":768,"height":768},"seed":42}'
check "the int4 picture is another than int8's: each lane is its own artifact" differ $OUT/u16.png $OUT/u16-int4.png
check "U1.6's picture is another than sensenova-u1-fast's of the same prompt and seed" differ $OUT/u16.png $OUT/fast768.png

# 5. Edit a photo by name on both lanes.
SIZE=$(dims $PHOTO); cp $PHOTO $OUT/photo.png
say "      photo: ${PHOTO:t} $SIZE"
edit u16-edit $U16 $PHOTO "$INSTRUCTION"
check "U1.6 edits the photo by name at its size ($SIZE) in four steps on int8" ran u16-edit $U16 int8 4 $SIZE
edit u16-edit-int4 $U16 $PHOTO "$INSTRUCTION" '{"x-gaea.lane":"int4"}'
check "U1.6 edits the photo by name on int4 at its size" ran u16-edit-int4 $U16 int4 4 $SIZE
check "each edit changed the photo" $PY -c "
import numpy as np; from PIL import Image
o=np.asarray(Image.open('$PHOTO').convert('RGB')).astype(int)
for f in ('$OUT/u16-edit.png', '$OUT/u16-edit-int4.png'):
    d=float(np.abs(np.asarray(Image.open(f).convert('RGB')).astype(int)-o).mean()); print(f, 'mean abs change', d); assert d > 0.5"

# 6. What U1.6 ignores.
gen ignore $U16 '{"size":{"width":512,"height":512},"seed":42,"negative_prompt":"blurry"}' '{"x-sensenova.think":true}'
check "a negative prompt is reported ignored, and think mode, which its offer doesn't list, isn't run" py "
import json; j=json.load(open('$OUT/job-ignore.json')); c=[w['code'] for w in j.get('warnings', [])]; print(j.get('outcome'), c, j.get('error'))
e=j['result']['effective']['model_params']['x-gaea.worker']['effective']
assert j['outcome']=='succeeded' and 'negative_prompt_ignored' in c and 'x-sensenova.think' not in e and 'negative_prompt' not in e, e"

# 7. An earlier model.
gen fast $FAST '{"size":{"width":512,"height":512},"seed":42}'

pkill -TERM -f "$GAEA --headless --port $P"; for _ in {1..100}; do pgrep -f "$GAEA --headless --port $P" > /dev/null || break; sleep 0.2; done

# 4, 5, 7 against the in-process reference, after Gaea has stopped (one model resident at a time).
if [[ -x $INPROC ]]; then
  inproc u16 int8 --width 768 --height 768 --prompt "$PROMPT"
  check "U1.6 int8's picture is sensenova-inproc's, pixel for pixel" samepx $OUT/u16.png $OUT/inproc-u16.png
  inproc u16-int4 int4 --width 768 --height 768 --prompt "$PROMPT"
  check "U1.6 int4's picture is sensenova-inproc's, pixel for pixel" samepx $OUT/u16-int4.png $OUT/inproc-u16-int4.png
  inproc u16-edit int8 --image $PHOTO --prompt "$INSTRUCTION"
  check "U1.6 int8's edit is sensenova-inproc's edit of the same photo, pixel for pixel" samepx $OUT/u16-edit.png $OUT/inproc-u16-edit.png
  inproc u16-edit-int4 int4 --image $PHOTO --prompt "$INSTRUCTION"
  check "U1.6 int4's edit is sensenova-inproc's edit of the same photo, pixel for pixel" samepx $OUT/u16-edit-int4.png $OUT/inproc-u16-edit-int4.png
  $INPROC --model $FAST --lane int8 --width 512 --height 512 --seed 42 --prompt "$PROMPT" --runs 1 --models-root "$MODELS" --out $OUT/inproc-fast.png > $OUT/inproc-fast.json 2>> $LOG
  check "sensenova-u1-fast by name is still sensenova-inproc's, pixel for pixel" samepx $OUT/fast.png $OUT/inproc-fast.png
  say "      in-process: $(cat $OUT/inproc-u16.json)"
else fail=$((fail+1)); say "FAIL  in-process comparisons: no $INPROC"; fi

mkdir -p "$OUT/sessions"; cp $H/Logs/sessions/*.gpp "$OUT/sessions/" 2>/dev/null
for s in $OUT/sessions/*.gpp; do check "transcript $(basename $s) passes validate.py" python3 tools/validate.py --transcript "$s"; done
say "== $pass passed, $fail failed"
exit $(( fail > 0 ))
