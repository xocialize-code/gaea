#!/bin/zsh
# Gaea 1.14.0 (AB-T-0700): a Klein job is announced on the fleet's GPU lock while it runs (`bridge gpu status` lists it as
# tenant `gaea`, keyed to its worker) and its claim is gone after.
#
#   OUT=<evidence-dir> [APP=…/Gaea.app] tools/check-gpu-lock.sh
#
# Needs /Users/Shared/fleet-gpu/announce (bridge gpu init), GAEA_GITHUB_TOKEN, Klein 4B Base under /Volumes/DEV_VOL1/Models.
set -u
APP=${APP:-/Volumes/Satechi/Development/gaea-mes-media-server/dist/Gaea.app}; G=$APP/Contents/MacOS/Gaea; C=$APP/Contents/Helpers/gaea
B=/Volumes/Satechi/Development/AgentBridge/BridgeCore/.build/release/bridge
H=/tmp/g114; P=17751; OUT=${OUT:?}; mkdir -p $OUT; rm -rf $H; mkdir -p $H
mes() { curl -s -H 'MES-Version: 0.1' "$@" }
GAEA_HOME=$H $G --headless --port $P --no-advertise --models-root /Volumes/DEV_VOL1/Models > $H.out 2>&1 &
for i in {1..50}; do [[ -S $H/operator.sock ]] && break; sleep 0.2; done
GAEA_HOME=$H $C plugins add https://github.com/xocialize-code/gaea-plugin-flux2-klein | head -1
submit() { mes -X POST http://127.0.0.1:$P/mes/v0/jobs -H 'Content-Type: application/json' -d "$1" | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])' }
settle() { local j; for i in {1..90}; do j=$(mes "http://127.0.0.1:$P/mes/v0/jobs/$1?wait=10"); print -r -- "$j" | python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["state"] in ("holding","purged") else 1)' && break; done; print -r -- "$j" }
GEN='{"operation":"image.generate","model":"klein-4b-base","inputs":{"prompt":"a red bicycle against a brick wall"},"params":{"seed":5,"size":{"width":1024,"height":1024}}}'
# 1. The lock lists the job while it runs.
id=$(submit "$GEN"); seen=""
for i in {1..400}; do if ls /Users/Shared/fleet-gpu/announce | grep -Eq '^[0-9]+\.gaea\.[0-9]+\.json$'; then seen=$($B gpu status </dev/null 2>&1); cat /Users/Shared/fleet-gpu/announce/*.gaea.[0-9]*.json > $OUT/claim.json; break; fi; sleep 0.25; done
print "== bridge gpu status during the job =="; print -r -- "$seen" | tee $OUT/gpu-status-during.txt
ls /Users/Shared/fleet-gpu/announce | tee $OUT/announce-during.txt
settle $id > $OUT/job-announced.json
sleep 1; print "== after ==" ; ls /Users/Shared/fleet-gpu/announce | tee $OUT/announce-after.txt
python3 - $OUT/job-announced.json $OUT/job-announced.json <<'PY'
import json,sys
a=json.load(open(sys.argv[1])); r=json.load(open(sys.argv[2]))
print('announced job:', a['outcome'], [w['code'] for w in a.get('warnings',[])])
print('restarted job:', r['outcome'], [w['code'] for w in r.get('warnings',[])], r['result']['effective']['model_params']['x-gaea.worker'].get('requeued'))
for w in r.get('warnings',[]): print('   ', w['code'], '-', w['message'])
PY
GAEA_HOME=$H $C crashes | head -3
ls /Users/Shared/fleet-gpu/announce
pkill -TERM -f "$G --headless --port $P"; sleep 2; rm -rf $H
