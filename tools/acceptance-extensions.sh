#!/bin/zsh
# Gaea 1.15.1's acceptance (AB-A-0388): a plugin option is listed only on the operations whose offers take it, and
# one a model doesn't take is reported, not dropped. Before 1.15.1 image.edit, fill and extend listed SenseNova's
# x-sensenova.think (generate's), an edit sent with it succeeded without a warning, and a distilled model sent it on
# generate dropped it without one.
#
#   1. gaea-plugin-z-image and gaea-plugin-sensenova by repo URL.
#   2. image.generate lists x-sensenova.think; image.edit, fill and extend don't (it is generate-only), and Z-Image's
#      x-zimage.steps, which its edit offer takes too, stays on edit. Every operation's options are written to
#      extensions.txt, for comparing two builds.
#   3. image.edit naming sensenova-u1 with x-sensenova.think is refused at submit: 422 unsupported_parameter.
#   4. image.generate naming sensenova-u1-fast with x-sensenova.think runs and warns param_ignored once, for that option.
#   5. image.generate naming sensenova-u1 with x-sensenova.think runs it: no warning, and the worker reports it.
#   6. image.generate naming z-image-turbo with x-zimage.steps: taken, no warning.
#
#   tools/acceptance-extensions.sh <short-work-dir> <evidence-dir>
#
# Needs APP (default dist/Gaea.app), GAEA_GITHUB_TOKEN, MODELS (default /Volumes/DEV_VOL1/Models) with Z-Image Turbo,
# SenseNova-U1.5's base and its 8-step distillation. P sets the port (never the operator's 17630). ONLY=offers runs
# sections 1 to 3 (no GPU), which is how the build before is compared.
set -uo pipefail
cd "${0:A:h}/.."
WORK=${1:?work dir}; OUT=${2:?evidence dir}
APP=${APP:-dist/Gaea.app}
GAEA="$APP/Contents/MacOS/Gaea"; CLI="$APP/Contents/Helpers/gaea"
MODELS=${MODELS:-/Volumes/DEV_VOL1/Models}
ONLY=${ONLY:-}; P=${P:-17688}
[[ $P == 17630 ]] && { print -u2 "17630 is the operator's Gaea"; exit 2 }
mkdir -p "$OUT"; rm -rf "$WORK"; mkdir -p "$WORK"
LOG="$OUT/acceptance.log"; : > "$LOG"
pass=0; fail=0
say() { print -r -- "$*" | tee -a "$LOG" }
check() { local name=$1; shift; if "$@" >> "$LOG" 2>&1; then pass=$((pass+1)); say "PASS  $name"; else fail=$((fail+1)); say "FAIL  $name"; fi }
mes() { curl -s -H 'MES-Version: 0.1' "$@" }
py() { python3 -c "$1" }
submit() { # body file, out file: the submit's HTTP status, then its answer
  mes -o "$2" -w '%{http_code}' -X POST "http://127.0.0.1:$P/mes/v0/jobs" -H 'Content-Type: application/json' --data-binary @$1
}
run() { # name, body JSON: the job as it ends
  local id j
  print -r -- "$2" > "$OUT/body-$1.json"
  submit "$OUT/body-$1.json" "$OUT/submit-$1.json" > "$OUT/status-$1.txt"
  id=$(py "import json; print(json.load(open('$OUT/submit-$1.json')).get('id',''))")
  if [[ -z $id ]]; then cp "$OUT/submit-$1.json" "$OUT/job-$1.json"
  else
    for _ in {1..360}; do
      j=$(mes "http://127.0.0.1:$P/mes/v0/jobs/$id?wait=10")
      print -r -- "$j" | python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["state"] in ("holding","purged") else 1)' && break
    done
    print -r -- "$j" > "$OUT/job-$1.json"
  fi
  say "      $1: HTTP $(<$OUT/status-$1.txt) $(py "import json; j=json.load(open('$OUT/job-$1.json')); r=j.get('result') or {}; w=(r.get('effective') or {}).get('model_params',{}).get('x-gaea.worker',{}); print(j.get('outcome'), (r.get('provenance') or {}).get('model',{}).get('id'), w.get('seconds'), [(x['code'], x.get('param')) for x in j.get('warnings', [])], (j.get('error') or {}).get('code',''), (j.get('error') or {}).get('message','')[:160])")"
}
gen() { # name, model, params, extensions
  run $1 "$(py "import json; print(json.dumps({'operation':'image.generate','model':'$2','params':json.loads('$3'),'extensions':json.loads('$4'),'inputs':{'prompt':'a red fox sitting in a snowy forest at sunrise, photorealistic'}}))")"
}
warnings() { # name, expected [(code, param)] as Python
  py "import json; j=json.load(open('$OUT/job-$1.json')); w=[(x['code'], x.get('param')) for x in j.get('warnings', [])]
print(j.get('outcome'), w); assert j['outcome']=='succeeded'; ignored=[x for x in w if x[0]=='param_ignored']; assert ignored==$2, ignored"
}

say "# Plugin options acceptance $(date -u +%FT%TZ): Gaea $(defaults read "${APP:A}/Contents/Info" CFBundleShortVersionString 2>/dev/null)"
say "host: $(sysctl -n hw.model), $(( $(sysctl -n hw.memsize) / 1073741824 )) GB, macOS $(sw_vers -productVersion)"
H=$WORK/home
GAEA_HOME=$H "$GAEA" --headless --port $P --no-advertise --models-root "$MODELS" > "$H.out" 2>&1 &
GPID=$!
trap 'kill $GPID 2>/dev/null; wait $GPID 2>/dev/null' EXIT
for _ in {1..100}; do curl -s -o /dev/null "http://127.0.0.1:$P/mes/v0/health" && break; sleep 0.2; done

# 1. Install.
check "add gaea-plugin-z-image by repo URL" zsh -c "GAEA_HOME=$H $CLI plugins add https://github.com/xocialize-code/gaea-plugin-z-image | tee $OUT/plugins-z-image.txt | grep -q 'Installed'"
check "add gaea-plugin-sensenova by repo URL" zsh -c "GAEA_HOME=$H $CLI plugins add https://github.com/xocialize-code/gaea-plugin-sensenova | tee $OUT/plugins-sensenova.txt | grep -q 'Installed'"

# 2. Where each option is listed.
mes "http://127.0.0.1:$P/mes/v0/operations" > "$OUT/operations.json"
py "import json
for o in json.load(open('$OUT/operations.json'))['operations']:
    print(o['operation'], sorted(e['name'] for e in o.get('extensions') or []))" > "$OUT/extensions.txt"
sed 's/^/      /' "$OUT/extensions.txt" | tee -a "$LOG"
check "image.generate lists x-sensenova.think" py "
import json; ops={o['operation']: o for o in json.load(open('$OUT/operations.json'))['operations']}
names={e['name'] for e in ops['image.generate'].get('extensions') or []}; print(names); assert 'x-sensenova.think' in names"
check "image.edit, fill and extend don't list it, a generate-only option" py "
import json; ops={o['operation']: o for o in json.load(open('$OUT/operations.json'))['operations']}
for op in ('image.edit', 'image.fill', 'image.extend'):
    names={e['name'] for e in (ops.get(op) or {}).get('extensions') or []}; print(op, op in ops, names)
    assert 'x-sensenova.think' not in names"
check "image.edit still lists x-zimage.steps, which Z-Image's edit offer takes" py "
import json; ops={o['operation']: o for o in json.load(open('$OUT/operations.json'))['operations']}
names={e['name'] for e in ops['image.edit'].get('extensions') or []}; print(names); assert 'x-zimage.steps' in names"

# 3. Think on an edit is refused at submit.
U=$(mes -X POST "http://127.0.0.1:$P/mes/v0/uploads" -H 'Content-Type: image/png' --data-binary @Apps/Gaea/Icon/artwork.png | py "import json,sys; print(json.load(sys.stdin)['upload_id'])")
run edit-think "{\"operation\":\"image.edit\",\"model\":\"sensenova-u1\",\"params\":{\"seed\":1},\"extensions\":{\"x-sensenova.think\":true},\"inputs\":{\"images\":[{\"upload\":\"$U\"}],\"instruction\":\"make it blue\"}}"
check "image.edit naming sensenova-u1 with x-sensenova.think is refused at submit: 422 unsupported_parameter" py "
import json; j=json.load(open('$OUT/job-edit-think.json')); s=open('$OUT/status-edit-think.txt').read().strip(); print(s, j)
assert s=='422' and (j.get('error') or j).get('code')=='unsupported_parameter' and (j.get('error') or j).get('param')=='x-sensenova.think'"

if [[ $ONLY != offers ]]; then
  # 4. A distilled model sent think: run, and say so.
  gen fast-think sensenova-u1-fast '{"size":{"width":512,"height":512},"seed":42}' '{"x-sensenova.think":true}'
  check "sensenova-u1-fast with x-sensenova.think runs and warns param_ignored once, for that option" warnings fast-think "[('param_ignored', 'x-sensenova.think')]"
  # 5. The base model runs it.
  gen base-think sensenova-u1 '{"size":{"width":512,"height":512},"seed":42}' '{"x-sensenova.think":true,"x-sensenova.steps":8}'
  check "sensenova-u1 with x-sensenova.think runs it: no param_ignored" warnings base-think "[]"
  check "and the worker reports think and the 8 steps asked" py "
import json; e=json.load(open('$OUT/job-base-think.json'))['result']['effective']['model_params']['x-gaea.worker']['effective']; print(e)
assert e.get('x-sensenova.think') is True and e.get('x-sensenova.steps')==8"
  # 6. An option the model takes.
  gen zimage-steps z-image-turbo '{"size":{"width":512,"height":512},"seed":42}' '{"x-zimage.steps":6}'
  check "z-image-turbo with x-zimage.steps: taken, no param_ignored" warnings zimage-steps "[]"
  check "and the worker reports the 6 steps asked" py "
import json; e=json.load(open('$OUT/job-zimage-steps.json'))['result']['effective']['model_params']['x-gaea.worker']['effective']; print(e)
assert e.get('x-zimage.steps')==6"
fi

say "$pass passed, $fail failed"
[[ $fail == 0 ]]
