#!/bin/zsh
# AB-A-0384's acceptance: web pages from the operator's browser origins can call Gaea's MES API, and nothing else changes.
#
#   1. No Origin header (a native client): the reply is as before, with no CORS header.
#   2. An origin given with --allow-origin: its preflight is 204 with the CORS headers and Private Network Access; a GET
#      and an error reply carry Access-Control-Allow-Origin and Vary: Origin.
#   3. Any other origin: 403 origin_not_allowed, preflight or not.
#   4. `gaea origins add` applies at once and `remove` takes it away at once; wildcards, null and paths are refused, by
#      the CLI and by --allow-origin.
#   5. The operator's list is kept across a restart; --allow-origin isn't.
#
#   tools/acceptance-origins.sh <short-work-dir> <evidence-dir>
#
# Needs APP (default dist/Gaea.app; or GAEA and CLI, the two binaries). No plugins, no weights, no GPU.
set -uo pipefail
cd "${0:A:h}/.."
WORK=${1:?work dir}; OUT=${2:?evidence dir}
APP=${APP:-dist/Gaea.app}
GAEA=${GAEA:-$APP/Contents/MacOS/Gaea}; CLI=${CLI:-$APP/Contents/Helpers/gaea}
P=${PORT:-17721}; U=http://127.0.0.1:$P/mes/v0
A=http://127.0.0.1:5185; B=https://vrmxstudio.com; LAUNCH=http://localhost:3000; OTHER=http://evil.example
mkdir -p "$OUT"; rm -rf "$WORK"; mkdir -p "$WORK"
H=$WORK/h
LOG="$OUT/acceptance.log"; : > "$LOG"
pass=0; fail=0
say() { print -r -- "$*" | tee -a "$LOG" }
check() { local name=$1; shift; if "$@" >> "$LOG" 2>&1; then pass=$((pass+1)); say "PASS  $name"; else fail=$((fail+1)); say "FAIL  $name"; fi }
gaea() { GAEA_HOME=$H "$CLI" "$@" }
start() {
  GAEA_HOME=$H "$GAEA" --headless --port $P --no-advertise "$@" >> "$WORK/gaea.out" 2>&1 &
  for _ in {1..80}; do curl -s -o /dev/null $U/engine && return; sleep 0.25; done; say "Gaea didn't start"
}
stop() { pkill -TERM -f "$GAEA --headless --port $P"; for _ in {1..100}; do pgrep -f "$GAEA --headless --port $P" > /dev/null || break; sleep 0.2; done }
# headers <file> <curl args…>: the reply's status line and headers, lower-cased names, kept as evidence.
headers() { local f=$OUT/$1; shift; curl -s -D "$f" -o /dev/null "$@"; tr -d '\r' < "$f" > "$f.t" && mv "$f.t" "$f" }
has() { grep -qi "^$2" "$OUT/$1" }
status() { head -1 "$OUT/$1" | grep -q " $2" }
preflight() { headers "$1" -X OPTIONS $U/operations -H "Origin: $2" -H 'Access-Control-Request-Method: POST' \
  -H 'Access-Control-Request-Headers: mes-version,content-type' -H 'Access-Control-Request-Private-Network: true' }

say "# Browser origins (AB-A-0384) $(date -u +%FT%TZ): Gaea $("$GAEA" --version 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])')"
start --allow-origin "HTTP://localhost:3000/"

say "## 1. No Origin"
headers native.txt $U/operations -H 'MES-Version: 0.1'
check "a native client's reply is 200 with no CORS header" zsh -c "head -1 '$OUT/native.txt' | grep -q ' 200' && ! grep -qi '^access-control' '$OUT/native.txt'"

say "## 2. An origin from --allow-origin (normalized to $LAUNCH)"
preflight pre-launch.txt $LAUNCH
check "its preflight is 204" status pre-launch.txt 204
check "  with Access-Control-Allow-Origin: $LAUNCH" has pre-launch.txt "access-control-allow-origin: $LAUNCH"
check "  with Allow-Methods including POST" zsh -c "grep -i '^access-control-allow-methods:' '$OUT/pre-launch.txt' | grep -q POST"
check "  with Allow-Headers including MES-Version and Content-Type" zsh -c "grep -i '^access-control-allow-headers:' '$OUT/pre-launch.txt' | grep -i mes-version | grep -qi content-type"
check "  with Access-Control-Allow-Private-Network: true" has pre-launch.txt "access-control-allow-private-network: true"
check "  with Vary: Origin" has pre-launch.txt "vary: origin"
headers get-launch.txt $U/operations -H "Origin: $LAUNCH" -H 'MES-Version: 0.1'
check "a GET is 200 with Access-Control-Allow-Origin, Vary and Expose-Headers (MES-Request-Id)" zsh -c "head -1 '$OUT/get-launch.txt' | grep -q ' 200' && grep -qi '^access-control-allow-origin: $LAUNCH' '$OUT/get-launch.txt' && grep -qi '^vary: origin' '$OUT/get-launch.txt' && grep -i '^access-control-expose-headers:' '$OUT/get-launch.txt' | grep -qi mes-request-id"
headers err-launch.txt $U/operations -H "Origin: $LAUNCH" -H 'MES-Version: 9.9'
check "an error reply (an unsupported MES-Version) carries them too" zsh -c "head -1 '$OUT/err-launch.txt' | grep -q ' 400' && grep -qi '^access-control-allow-origin: $LAUNCH' '$OUT/err-launch.txt' && grep -qi '^vary: origin' '$OUT/err-launch.txt'"

say "## 3. Another origin"
preflight pre-other.txt $OTHER
check "its preflight is 403 with no Access-Control-Allow-Origin" zsh -c "head -1 '$OUT/pre-other.txt' | grep -q ' 403' && ! grep -qi '^access-control-allow-origin' '$OUT/pre-other.txt'"
curl -s $U/operations -H "Origin: $OTHER" -H 'MES-Version: 0.1' > "$OUT/get-other.json"
check "its GET is origin_not_allowed" grep -q '"origin_not_allowed"' "$OUT/get-other.json"

say "## 4. gaea origins"
gaea origins >> "$LOG" 2>&1
check "the operator's list starts empty (the launch's origin is shown apart)" zsh -c "GAEA_HOME=$H $CLI origins --json | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"origins\"]==[] and d[\"serving\"]==[\"$LAUNCH\"], d'"
preflight pre-a-before.txt $A
check "$A is refused before it's added" status pre-a-before.txt 403
gaea origins add "$A" | tee -a "$LOG"
gaea origins add "$B/" | tee -a "$LOG"
preflight pre-a.txt $A; preflight pre-b.txt $B
check "added, $A is answered at once (204, its own origin)" zsh -c "head -1 '$OUT/pre-a.txt' | grep -q ' 204' && grep -qi '^access-control-allow-origin: $A' '$OUT/pre-a.txt'"
check "added as $B/, $B is answered (normalized)" zsh -c "head -1 '$OUT/pre-b.txt' | grep -q ' 204' && grep -qi '^access-control-allow-origin: $B' '$OUT/pre-b.txt'"
for bad in '*' 'null' 'http://127.0.0.1:5185/editor' 'ftp://example.com' 'http://*.example.com'; do
  check "gaea origins add '$bad' is refused" zsh -c "! GAEA_HOME=$H $CLI origins add '$bad'"
done
check "--allow-origin null stops the launch (exit 2)" zsh -c "GAEA_HOME=$WORK/x '$GAEA' --headless --port $((P+1)) --allow-origin null; test \$? -eq 2"
gaea origins remove "$B" | tee -a "$LOG"
preflight pre-b-removed.txt $B
check "removed, $B is refused at once" status pre-b-removed.txt 403
stop

say "## 5. A restart"
start
preflight pre-a-restart.txt $A; preflight pre-launch-restart.txt $LAUNCH
check "the operator's $A is still answered" status pre-a-restart.txt 204
check "the last launch's $LAUNCH isn't" status pre-launch-restart.txt 403
gaea origins remove "$A" | tee -a "$LOG"
stop

say ""
say "$pass passed, $fail failed"
cp "$WORK/gaea.out" "$OUT/gaea.out" 2>/dev/null
rm -rf "$WORK"
(( fail == 0 ))
