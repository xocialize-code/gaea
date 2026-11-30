#!/bin/zsh
# AB-A-0359's acceptance through Gaea: from `image.fill`'s and `image.extend`'s descriptors alone, with no job sent, a
# client can tell whether a prompt will be used (`supports.prompt` on each offer, MES Image §2.1).
#
#   A. The Forge pack only: no offer says it uses a prompt, and `lama-inpaint` says it doesn't.
#   B. FLUX.2 Klein added: `klein-4b` and `klein-4b-base` say they do, and `lama-inpaint` still doesn't.
#   C. The same two plugins at an 18 GB budget (three quarters of a 24 GB Mac): Klein fits no lane, so Gaea doesn't
#      offer it, and the descriptors read as A's. This is the case only Gaea can show: the budget is Gaea's, and a
#      model that fits no lane never reaches the normalizer (`PluginOffers.live`).
#
# The key comes with the media-engine-spec and pixel-agency-normalizer releases that answer AB-A-0359. On a Gaea that
# pins neither, the script still shows which models each case offers, and every check on the key fails.
#
#   tools/acceptance-prompt-key.sh <short-work-dir> <evidence-dir>
#
# Needs APP (default dist/Gaea.app; or GAEA and CLI, the two binaries) and GAEA_GITHUB_TOKEN. No job runs, so no
# weights and no GPU.
set -uo pipefail
cd "${0:A:h}/.."
WORK=${1:?work dir}; OUT=${2:?evidence dir}
APP=${APP:-dist/Gaea.app}
GAEA=${GAEA:-$APP/Contents/MacOS/Gaea}; CLI=${CLI:-$APP/Contents/Helpers/gaea}
ORG=https://github.com/xocialize-code
mkdir -p "$OUT"; rm -rf "$WORK"; mkdir -p "$WORK/root"
LOG="$OUT/acceptance.log"; : > "$LOG"
pass=0; fail=0
say() { print -r -- "$*" | tee -a "$LOG" }
check() { local name=$1; shift; if "$@" >> "$LOG" 2>&1; then pass=$((pass+1)); say "PASS  $name"; else fail=$((fail+1)); say "FAIL  $name"; fi }
mes() { curl -s -H 'MES-Version: 0.1' "$@" }
gaea() { GAEA_HOME=$H "$CLI" "$@" }
start() { H=$WORK/$1; P=$2; shift 2
  GAEA_HOME=$H "$GAEA" --headless --port $P --no-advertise --models-root "$WORK/root" "$@" > "$H.out" 2>&1 &
  for _ in {1..50}; do [[ -S $H/operator.sock ]] && return; sleep 0.2; done; say "Gaea didn't start" }
stop() { pkill -TERM -f "$GAEA --headless --port $P"; for _ in {1..100}; do pgrep -f "$GAEA --headless --port $P" > /dev/null || break; sleep 0.2; done }
add() { gaea plugins add "$@" | head -1 | tee -a "$LOG" }
# ops <name>: the descriptors, kept, and a line for each of fill and extend saying what every offer states.
ops() {
  mes "http://127.0.0.1:$P/mes/v0/operations" > "$OUT/$1.json"
  say "$(python3 - "$OUT/$1.json" <<'PYEOF'
import json, sys
d = {o['operation']: o for o in json.load(open(sys.argv[1]))['operations']}
for op in ('image.fill', 'image.extend'):
    ms = d.get(op, {}).get('models', [])
    print('      %s: %s' % (op, ', '.join('%s prompt=%s' % (m['id'], (m.get('supports') or {}).get('prompt', 'absent')) for m in ms) or 'not offered'))
PYEOF
)"
}
# says <name> <python over S>: S maps each of fill and extend to {model id: supports.prompt, or None when absent}.
says() { python3 -c "
import json
d = {o['operation']: o for o in json.load(open('$OUT/$1.json'))['operations']}
S = {op: {m['id']: (m.get('supports') or {}).get('prompt') for m in d.get(op, {}).get('models', [])} for op in ('image.fill', 'image.extend')}
$2" }

say "# An offer says whether it uses the prompt (AB-A-0359) $(date -u +%FT%TZ): Gaea $("$GAEA" --version 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])'), plugins from GitHub"

say "## A. The Forge pack only"
start a 17701
add $ORG/gaea-plugin-forge
ops a
check "A: fill and extend offer lama-inpaint alone" says a "
for op, m in S.items(): assert list(m) == ['lama-inpaint'], (op, m)"
check "A: lama-inpaint says it doesn't use a prompt" says a "
for op, m in S.items(): assert m.get('lama-inpaint') is False, (op, m)"
check "A: so no offer says it uses one" says a "
for op, m in S.items(): assert m and True not in m.values() and None not in m.values(), (op, m)"

say "## B. FLUX.2 Klein added"
add $ORG/gaea-plugin-flux2-klein
ops b
check "B: fill and extend offer klein-4b and klein-4b-base beside lama-inpaint" says b "
for op, m in S.items(): assert set(m) == {'lama-inpaint', 'klein-4b', 'klein-4b-base'}, (op, m)"
check "B: klein-4b and klein-4b-base say they use a prompt" says b "
for op, m in S.items(): assert m.get('klein-4b') is True and m.get('klein-4b-base') is True, (op, m)"
check "B: lama-inpaint still says it doesn't" says b "
for op, m in S.items(): assert m.get('lama-inpaint') is False, (op, m)"
stop

say "## C. The same two plugins at an 18 GB budget"
start a 17701 --budget-bytes 18000000000
gaea models > "$OUT/c-models.txt" 2>&1
ops c
check "C: both plugins are installed, and no Klein lane fits the budget" zsh -c "GAEA_HOME=$H $CLI plugins | grep -c '^on  com.xocialize' | grep -qx 2 && grep 'klein-4b ' '$OUT/c-models.txt' | grep -q 'not offered: no lane fits'"
check "C: fill and extend offer lama-inpaint alone" says c "
for op, m in S.items(): assert list(m) == ['lama-inpaint'], (op, m)"
check "C: and no offer says it uses a prompt: lama-inpaint says it doesn't" says c "
for op, m in S.items(): assert m.get('lama-inpaint') is False and True not in m.values(), (op, m)"
stop

say ""
say "$pass passed, $fail failed"
rm -rf "$WORK"
(( fail == 0 ))
