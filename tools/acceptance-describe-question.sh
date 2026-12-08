#!/bin/zsh
# Gaea 1.16.0's acceptance (AB-A-0390): image.describe takes a question (MES RFC 0014, media-engine-spec 0.19.0,
# pixel-agency-normalizer 0.7.0) and Mage-VL answers it, for vrmx-studio's reading of a dress into its pattern schema.
#
#   1. gaea-plugin-mage-vl by repo URL.
#   2. image.describe lists the optional text input question, and mage-vl states supports.question.
#   3. Without a question nothing changes: caption, alt_text and tags, no answer.
#   4. A plain question is answered as text: answer and language, no caption, no json.
#   5. vrmx-studio's kind of question (a JSON object with fixed lists) comes back with json parsed, an object with
#      every key asked and each value from its list. What it says about the dress is printed for vrmx-studio to score.
#   6. The same question again gives the same answer (greedy decoding).
#   7. Each answer is word for word mage-vl-inproc's for the same picture and question (run after Gaea stops).
#   8. A question of only whitespace is refused: 400 invalid_request, param question.
#
#   tools/acceptance-describe-question.sh <short-work-dir> <evidence-dir>
#
# Needs APP (default dist/Gaea.app), GAEA_GITHUB_TOKEN, MODELS (default /Volumes/DEV_VOL1/Models) with Mage-VL's weights,
# PICTURE (default vrmx-studio's step-2c dress picture on DEV_VOL1; kept out of git), and INPROC (default
# ../gaea-plugin-mage-vl/.build/out/Products/Release/mage-vl-inproc). P sets the port (never the operator's 17630).
set -uo pipefail
cd "${0:A:h}/.."
WORK=${1:?work dir}; OUT=${2:?evidence dir}
APP=${APP:-dist/Gaea.app}
GAEA="$APP/Contents/MacOS/Gaea"; CLI="$APP/Contents/Helpers/gaea"
MODELS=${MODELS:-/Volumes/DEV_VOL1/Models}
PICTURE=${PICTURE:-/Volumes/DEV_VOL1/vrmx-clothing/dress-step2c/picture-s7.png}
INPROC=${INPROC:-../gaea-plugin-mage-vl/.build/out/Products/Release/mage-vl-inproc}
P=${P:-17693}
[[ $P == 17630 ]] && { print -u2 "17630 is the operator's Gaea"; exit 2 }
mkdir -p "$OUT"; rm -rf "$WORK"; mkdir -p "$WORK"
LOG="$OUT/acceptance.log"; : > "$LOG"
pass=0; fail=0
say() { print -r -- "$*" | tee -a "$LOG" }
check() { local name=$1; shift; if "$@" >> "$LOG" 2>&1; then pass=$((pass+1)); say "PASS  $name"; else fail=$((fail+1)); say "FAIL  $name"; fi }
mes() { curl -s -H 'MES-Version: 0.1' "$@" }
py() { python3 -c "$1" }

PLAIN="What colour is the dress? Answer with one word."
SCHEMA='Look at the dress in this picture and answer with only a JSON object, no other text, with exactly these keys and one value from each list:
{"bodice": "fitted | loose | empire",
 "neckline": "round | square | V | boat",
 "collar": "yes | no",
 "sleeve": "none | cap | short puff | short straight | long",
 "cuff": "yes | no",
 "waist_seam": "yes | no",
 "sash_or_belt": "yes | no",
 "skirt": "straight | A-line | half circle | full circle",
 "skirt_fullness": "plain | gathered | pleated",
 "length": "above knee | knee | below knee | midi | ankle",
 "main_colour": "a colour name"}'
print -rn -- "$PLAIN" > "$OUT/question-plain.txt"; print -rn -- "$SCHEMA" > "$OUT/question-schema.txt"

say "# describe with a question $(date -u +%FT%TZ): Gaea $(defaults read "${APP:A}/Contents/Info" CFBundleShortVersionString 2>/dev/null), picture ${PICTURE:t}"
say "host: $(sysctl -n hw.model), $(( $(sysctl -n hw.memsize) / 1073741824 )) GB, macOS $(sw_vers -productVersion)"
H=$WORK/home
GAEA_HOME=$H "$GAEA" --headless --port $P --no-advertise --models-root "$MODELS" > "$H.out" 2>&1 &
GPID=$!
for _ in {1..100}; do curl -s -o /dev/null "http://127.0.0.1:$P/mes/v0/health" && break; sleep 0.2; done

# 1. Install.
check "add gaea-plugin-mage-vl by repo URL" zsh -c "GAEA_HOME=$H $CLI plugins add https://github.com/xocialize-code/gaea-plugin-mage-vl | tee $OUT/plugins.txt | grep -q 'Installed'"

# 2. The descriptor.
mes "http://127.0.0.1:$P/mes/v0/operations" > "$OUT/operations.json"
check "image.describe lists the optional text input question, and mage-vl states supports.question" py "
import json; d={o['operation']: o for o in json.load(open('$OUT/operations.json'))['operations']}['image.describe']
q=[i for i in d['inputs'] if i['name']=='question']; m={x['id']: x for x in d['models']}['mage-vl']; print(q, m.get('supports'))
assert q and q[0]['kind']=='text' and not q[0].get('required') and (m.get('supports') or {}).get('question') is True"

run() { # name, question file or '' : the job as it ends, its description in <name>.json
  local id j U
  # An upload is used once (MES Base): each job sends the picture again.
  U=$(mes -X POST "http://127.0.0.1:$P/mes/v0/uploads" -H 'Content-Type: image/png' --data-binary @$PICTURE | py "import json,sys; print(json.load(sys.stdin)['upload_id'])")
  py "import json; q='$2'; b={'operation':'image.describe','model':'mage-vl','inputs':{'image':{'upload':'$U'}}}
if q: b['inputs']['question']=open(q).read()
print(json.dumps(b))" > "$OUT/body-$1.json"
  mes -o "$OUT/submit-$1.json" -w '%{http_code}' -X POST "http://127.0.0.1:$P/mes/v0/jobs" -H 'Content-Type: application/json' \
    --data-binary @$OUT/body-$1.json > "$OUT/status-$1.txt"
  id=$(py "import json; print(json.load(open('$OUT/submit-$1.json')).get('id',''))")
  if [[ -z $id ]]; then cp "$OUT/submit-$1.json" "$OUT/job-$1.json"
  else
    for _ in {1..120}; do
      j=$(mes "http://127.0.0.1:$P/mes/v0/jobs/$id?wait=10")
      print -r -- "$j" | python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["state"] in ("holding","purged") else 1)' && break
    done
    print -r -- "$j" > "$OUT/job-$1.json"
    mes "http://127.0.0.1:$P$(py "import json; print(json.load(open('$OUT/job-$1.json'))['result']['outputs'][0]['href'])")" > "$OUT/$1.json"
  fi
  say "      $1: HTTP $(<$OUT/status-$1.txt) $(py "import json; j=json.load(open('$OUT/job-$1.json')); t=(j.get('result') or {}).get('provenance',{}).get('timings',{}); print(j.get('outcome'), t.get('run_ms'), 'ms', (j.get('error') or {}).get('code',''), (j.get('error') or {}).get('message','')[:120])")"
}

# 3. No question.
run caption ''
check "without a question: caption, alt_text and tags, no answer" py "
import json; d=json.load(open('$OUT/caption.json')); print(d)
assert d.get('caption') and d.get('alt_text') and isinstance(d.get('tags'), list) and 'answer' not in d"

# 4. A plain question.
run plain $OUT/question-plain.txt
check "a plain question is answered as text: answer and language, no caption, no json" py "
import json; d=json.load(open('$OUT/plain.json')); print(d)
assert d.get('answer') and d.get('language')=='en' and 'caption' not in d and 'tags' not in d and 'json' not in d"

# 5. The schema question.
run schema $OUT/question-schema.txt
check "the schema question comes back with json parsed: every key asked, each value from its list" py "
import json; d=json.load(open('$OUT/schema.json')); j=d.get('json'); print(d.get('answer')); print(j)
lists={'bodice':['fitted','loose','empire'],'neckline':['round','square','V','boat'],'collar':['yes','no'],
 'sleeve':['none','cap','short puff','short straight','long'],'cuff':['yes','no'],'waist_seam':['yes','no'],'sash_or_belt':['yes','no'],
 'skirt':['straight','A-line','half circle','full circle'],'skirt_fullness':['plain','gathered','pleated'],
 'length':['above knee','knee','below knee','midi','ankle']}
assert isinstance(j, dict) and set(lists) | {'main_colour'} <= set(j), sorted(j or {})
bad={k: j[k] for k in lists if j[k] not in lists[k]}; assert not bad, bad"
say "      what Mage-VL read: $(py "import json; print(json.dumps(json.load(open('$OUT/schema.json')).get('json')))")"
say "      the dress (vrmx-studio, DRESS-PLAN §9): navy, short puff sleeves with white cuffs, a white waist sash, an A-line skirt"

# 6. Greedy.
run schema-again $OUT/question-schema.txt
check "the same question again gives the same answer" py "
import json; a, b = (json.load(open(f))['answer'] for f in ('$OUT/schema.json', '$OUT/schema-again.json')); assert a == b"

# 8. An empty question.
print -r -- '   ' > "$OUT/question-empty.txt"
run empty $OUT/question-empty.txt
check "a question of only whitespace is refused: 400 invalid_request, param question" py "
import json; s=open('$OUT/status-empty.txt').read().strip(); e=json.load(open('$OUT/job-empty.json')); e=e.get('error') or e; print(s, e)
assert s=='400' and e.get('code')=='invalid_request' and e.get('param')=='question'"

kill $GPID 2>/dev/null; wait $GPID 2>/dev/null

# 7. In process, after Gaea stops.
for q in plain schema; do
  $INPROC --image "$PICTURE" --question-file $OUT/question-$q.txt --models-root "$MODELS" > $OUT/inproc-$q.json 2>> $LOG
done
check "each answer is word for word mage-vl-inproc's for the same picture and question" py "
import json
for q in ('plain', 'schema'):
    a=json.load(open('$OUT/%s.json' % q))['answer']; b=json.loads(open('$OUT/inproc-%s.json' % q).read().strip().splitlines()[-1])['text']
    print(q, repr(a[:80]), repr(b[:80])); assert a == b, q"

say "$pass passed, $fail failed"
[[ $fail == 0 ]]
