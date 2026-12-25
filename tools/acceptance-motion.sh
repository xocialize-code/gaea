#!/bin/zsh
# motion.capture through a real headless Gaea with the demo plugin's stand-in (AB-A-0440), and MES's conformance suite on it.
# The plugin comes from its dist/ through tools/release-standin.py, so neither need be released. Gaea has a home and a port
# of its own: the operator's running Gaea isn't touched. No weights; about ten seconds.
#
#   tools/acceptance-motion.sh <evidence dir>
#
# Needs dist/Gaea.app (scripts/build-app.sh), ffmpeg, DEMO_DIST (../gaea-plugin-demo/dist, from its build-plugin.sh) and
# MES_CONFORMANCE (media-engine-spec's release mes-conformance). CONFORMANCE=no skips the suite.
set -uo pipefail
ROOT=${0:A:h:h}
OUT=${1:?evidence dir}; mkdir -p "$OUT"
WORK=/tmp/gm; rm -rf $WORK; mkdir -p $WORK
APP=${APP:-$ROOT/dist/Gaea.app}; GAEA="$APP/Contents/MacOS/Gaea"; CLI="$APP/Contents/Helpers/gaea"
MES=${MES_CONFORMANCE:-$ROOT/../media-engine-spec/.build/release/mes-conformance}
P=${PORT:-17790}; URL=http://127.0.0.1:$P; H=$WORK/home
LOG="$OUT/acceptance.log"; : > "$LOG"; pass=0; fail=0
say() { print -r -- "$*" | tee -a "$LOG" }
check() { local name=$1; shift; if "$@" >> "$LOG" 2>&1; then pass=$((pass+1)); say "PASS  $name"; else fail=$((fail+1)); say "FAIL  $name"; fi }
finish() { pkill -TERM -f "$GAEA --headless --port $P"; [[ -n ${STANDIN:-} ]] && kill $STANDIN 2>/dev/null; true }
trap finish EXIT INT TERM
unset GAEA_GITHUB_TOKEN GH_TOKEN GITHUB_TOKEN

D=${DEMO_DIST:-$ROOT/../gaea-plugin-demo/dist}; V=$(python3 -c "import json; print(json.load(open('$D/manifest.json'))['version'])")
R=$WORK/standin/xocialize-code/gaea-plugin-demo/v$V; mkdir -p $R; cp $D/demo-$V.gaeaplugin.zip $D/demo-$V.gaeaplugin.zip.sha256 $D/manifest.json $R/
python3 $ROOT/tools/release-standin.py $WORK/standin --port $((P + 1000)) > $WORK/standin.out 2>&1 & STANDIN=$!
sleep 1; export GAEA_GITHUB_API=http://127.0.0.1:$((P + 1000))
say "# motion.capture through Gaea $(defaults read "$APP/Contents/Info" CFBundleShortVersionString), demo $V, $(date -u +%FT%TZ), $(sysctl -n machdep.cpu.brand_string), macOS $(sw_vers -productVersion)"
GAEA_HOME=$H "$GAEA" --headless --port $P --no-advertise --models-root $WORK/models > $WORK/home.out 2>&1 &
for _ in {1..50}; do [[ -S $H/operator.sock ]] && break; sleep 0.2; done
export GAEA_HOME=$H
say "      $("$CLI" plugins add https://github.com/xocialize-code/gaea-plugin-demo 2>&1 | tail -1)"
python3 $ROOT/tools/acceptance-motion.py $URL $MES "$OUT" >> "$LOG" 2>&1; code=$?
grep -E '^(PASS|FAIL|      )' "$LOG" | tail -n +2; pass=$((pass + $(grep -c '^PASS' "$LOG"))); fail=$((fail + $(grep -c '^FAIL' "$LOG")))
[[ $code == 0 ]] || { say "FAIL  the script stopped (exit $code)"; fail=$((fail+1)); tail -12 "$LOG" }
if [[ ${CONFORMANCE:-yes} == yes ]]; then
  $MES engine $URL/mes/v0 --max-ttl-wait 0 -o "$OUT/conformance" > "$OUT/conformance.txt" 2>&1
  grep -E "^❌|^✅ MOTION|^➖ MOTION" "$OUT/conformance.txt" | cut -c1-150 | tee -a "$LOG"; tail -2 "$OUT/conformance.txt" | head -1 | tee -a "$LOG"
fi
cp $WORK/home.out "$OUT/gaea.out"
say "$pass passed, $fail failed"; [[ $fail == 0 ]]
