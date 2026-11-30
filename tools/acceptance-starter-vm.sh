#!/bin/zsh
# AB-T-0731's acceptance in a clean Mac (G-33, Gaea 1.12.0): the Get Started window, the `gaea://starter` link and a
# second copy of Gaea, in a throwaway clone of AppProbe's golden Tart VM (macOS 26, 16 GB), deleted afterwards. The link
# is tested here and not on the host, where a build of Gaea would compete with the installed one for the scheme.
#
# The guest's memory budget is 12 GB, so it is the small Mac of the design: the set is the Forge pack alone.
#
#   1. Gaea goes into /Applications: this checkout's build (APP, default dist/Gaea.app), or a release from GitHub (TAG).
#   2. First launch, no plugins: Get Started opens by itself, and says FLUX.2 Klein isn't offered on this Mac.
#   3. `gaea://starter` brings the window forward; a link with a query, and any other `gaea://` link, opens the console,
#      and none installs anything.
#   4. The window's Add installs the Forge pack and downloads LaMa; a Fill then runs on the guest's GPU.
#   5. With Gaea not running, the link starts it on Get Started.
#   6. With Gaea running headless, the link starts a second copy that shows the commands and touches nothing.
#
#   tools/acceptance-starter-vm.sh <evidence-dir>
#
# The window is read and clicked with AppProbe in the guest's Terminal, which holds the Accessibility grant.
set -uo pipefail
cd ${0:A:h:h}
OUT=${1:?evidence dir}; mkdir -p "$OUT"
APP=${APP:-dist/Gaea.app}; TAG=${TAG:-}
LOG=$OUT/acceptance.log; : > "$LOG"
APPPROBE=${APPPROBE_DIR:-${0:A:h:h:h}/AppProbe}
source $APPPROBE/VM/common.sh
VM=gaea-starter-$(date +%Y%m%d-%H%M%S)
WORK=$(mktemp -d -t gaea-starter-vm)
pass=0; fail=0
say() { print -r -- "$*" | tee -a "$LOG" }
check() { local name=$1; shift
  if "$@" >> "$LOG" 2>&1; then pass=$((pass+1)); say "PASS  $name"; else fail=$((fail+1)); say "FAIL  $name"; fi
}
g() { # a command in the guest; ssh's own failures (255) are retried, the command's are not
  local r
  for _ in 1 2 3; do vm_ssh $IP "$@"; r=$?; (( r == 255 )) || return $r; sleep 3; done
  return $r
}
cleanup() { tart stop $VM >/dev/null 2>&1; tart delete $VM >/dev/null 2>&1; rm -rf $WORK; true }
trap cleanup EXIT

# What goes in: the app (unless a release is downloaded), AppProbe, two pictures, and the window's steps as commands
# for the guest's Terminal. Each step writes its output and its exit status beside itself.
[[ -n $TAG ]] || ditto -c -k --keepParent "$APP" $WORK/app.zip
cp ${APPPROBE_BIN:-$APPPROBE/.build/release/appprobe} $WORK/appprobe
python3 - $WORK <<'PYEOF'
import struct, sys, zlib
def png(path, w, h, px):
    raw = b''.join(b'\x00' + bytes(v for x in range(w) for v in px(x, y)) for y in range(h))
    def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))
w, h = 768, 512
png(sys.argv[1] + '/image.png', w, h, lambda x, y: (30, 30, 40) if (x - 390) ** 2 + (y - 260) ** 2 < 3600 else (60 + x * 120 // w, 110 + y * 90 // h, 150 + (x + y) * 60 // (w + h)))
png(sys.argv[1] + '/mask.png', w, h, lambda x, y: (255, 255, 255) if 300 <= x <= 480 and 170 <= y <= 350 else (0, 0, 0))
PYEOF
step() { # step <name> <shell lines>: a command file the guest's Terminal runs
  print -r -- "#!/bin/zsh
P=\$HOME/starter/appprobe
{
$2
} > \$HOME/starter/$1.out 2>&1
echo \$? > \$HOME/starter/$1.exit" > $WORK/$1.command
  chmod +x $WORK/$1.command
}
step first '$P wait app=Gaea window="Get Started" text="Not offered on this Mac" timeout_ms=40000 && $P find app=Gaea window="Get Started" role=statictext && $P screenshot app=Gaea window="Get Started" path=$HOME/starter/get-started.png max_width=0 >/dev/null'
step add '$P act app=Gaea window="Get Started" id=starter-add action=press'
step after '$P wait app=Gaea window="Get Started" text="Installed (" timeout_ms=20000 && $P find app=Gaea window="Get Started" role=statictext && $P screenshot app=Gaea window="Get Started" path=$HOME/starter/after-add.png max_width=0 >/dev/null'
step cold '$P wait app=Gaea window="Get Started" text="Forge processing pack" timeout_ms=40000 && $P windows app=Gaea'
step second 'PID=$(pgrep -n -x Gaea); $P wait app=$PID text="Gaea is already running on this Mac" timeout_ms=40000 && $P find app=$PID role=statictext && $P screenshot app=$PID path=$HOME/starter/already-running.png max_width=0 >/dev/null'
ui() { # ui <name>: run that step in the guest's Terminal, print what it read, and return its status
  g "rm -f ~/starter/$1.exit ~/starter/$1.out; open -g -a Terminal ~/starter/$1.command
     for i in {1..120}; do [[ -f ~/starter/$1.exit ]] && break; sleep 1; done; cat ~/starter/$1.out 2>/dev/null; exit \$(cat ~/starter/$1.exit 2>/dev/null || echo 9)"
}

say "# The starter set in a clean Mac (AB-T-0731, G-33) $(date -u +%FT%TZ): $([[ -n $TAG ]] && print "Gaea $TAG from GitHub" || print "$APP, this checkout's build") in $VM, a clone of $GOLDEN"
tart clone $GOLDEN $VM
tart run $VM --no-graphics --dir="work:${WORK}:ro" >/dev/null 2>&1 &
IP=$(vm_wait_ip $VM) || { say "FAIL  the VM has no SSH"; exit 1 }
say "guest: $(g 'sw_vers -productVersion; sysctl -n hw.model hw.memsize' | tr '\n' ' ')at $IP"
check "the guest has never seen Gaea" g '! ls -d /Applications/Gaea.app ~/Library/Application\ Support/Gaea 2>/dev/null'

# 1. Install.
g 'S="/Volumes/My Shared Files/work"; mkdir -p ~/starter && cp "$S"/appprobe "$S"/*.command "$S"/*.png ~/starter/'
if [[ -n $TAG ]]; then
  URL=https://github.com/xocialize-code/gaea/releases/download/$TAG
  check "Gaea $TAG downloads from GitHub, matches its sha256 and goes into /Applications" g "set -e; mkdir -p ~/Downloads; cd ~/Downloads
    curl -sSfLO $URL/Gaea-${TAG#v}.zip; curl -sSfLO $URL/Gaea-${TAG#v}.zip.sha256; shasum -a 256 -c Gaea-${TAG#v}.zip.sha256
    ditto -x -k Gaea-${TAG#v}.zip . && mv Gaea.app /Applications/"
else
  check "this checkout's build goes into /Applications" g 'ditto -x -k "/Volumes/My Shared Files/work/app.zip" /Applications/ && ls -d /Applications/Gaea.app'
fi
g 'xattr -dr com.apple.quarantine /Applications/Gaea.app 2>/dev/null; true'
CLI=/Applications/Gaea.app/Contents/Helpers/gaea
say "Gaea in the guest: $(g '/Applications/Gaea.app/Contents/MacOS/Gaea --version')"
log_count() { g "$CLI logs -n 400 | grep -c '$1'" }   # how many of Gaea's log lines say this
plugins() { g "$CLI plugins" }
wait_log() { # wait_log <text> <n>: until Gaea's log has at least n lines that say it
  local n=0; for _ in {1..20}; do n=$(log_count "$1"); (( n >= $2 )) && return 0; sleep 1; done; print "$n lines say: $1"; return 1 }
STARTER='opened by a gaea:// link (the starter set)'; CONSOLE='opened by a gaea:// link (the console)'; SHOWN='app: showing Get Started'
no_plugins() { local p; p=$(plugins); print -r -- "$p"; [[ $p != *com.* ]] }
forge_alone() { local p; for _ in {1..120}; do p=$(plugins); [[ $p == *com.xocialize.gaea.forge* ]] && break; sleep 2; done
  print -r -- "$p"; [[ $p == *com.xocialize.gaea.forge* && $p != *flux2-klein* ]] }
same() { print "$1 = $2?"; (( $1 == $2 )) }

# 2. First launch.
g 'open /Applications/Gaea.app'
check "the app opens and serves" g "for i in {1..60}; do $CLI status >/dev/null 2>&1 && break; sleep 1; done; $CLI status | head -3"
check "a Gaea with no plugins opens on Get Started" wait_log "$SHOWN" 1
g "$CLI starter" > "$OUT/starter-guest.txt" 2>&1; cat "$OUT/starter-guest.txt" >> "$LOG"
check "gaea starter: on this guest's budget Klein isn't offered, and the Forge pack is to add" zsh -c "grep -q 'FLUX.2 Klein  not offered here: it needs a budget of 20.5 GB' '$OUT/starter-guest.txt' && grep -q 'Forge processing pack  to add' '$OUT/starter-guest.txt'"
check "the window says the same, read through accessibility" ui first

# 3. The link, while Gaea runs.
shown=$(log_count "$SHOWN")
check "macOS opens gaea://starter" g 'open gaea://starter'
check "  with Gaea, which takes it as the starter link" wait_log "$STARTER" 1
check "  and brings Get Started forward" wait_log "$SHOWN" $((shown + 1))
shown=$(log_count "$SHOWN")
g "open 'gaea://starter?plugin=https://github.com/example/plugin'"; g 'open gaea://plugins/add'
check "a link with a query, and any other gaea:// link, opens the console" wait_log "$CONSOLE" 2
check "  not Get Started" same $(log_count "$SHOWN") $shown
check "  and none of them installed anything" no_plugins

# 4. Add, in the window.
check "Add is pressed in the window" ui add
check "  the Forge pack is installed, and Klein is not" forge_alone
check "  LaMa's weights are downloaded" g "for i in {1..90}; do $CLI starter | grep -q 'lama-inpaint.*weights there' && break; sleep 2; done; $CLI starter | grep 'lama-inpaint'"
check "  the window says so" ui after
job() { # json body → the settled job (sed and grep: a vanilla guest has no python3)
  g "id=\$(curl -s -H 'MES-Version: 0.1' -X POST http://127.0.0.1:17630/mes/v0/jobs -H 'Content-Type: application/json' -d '$1' | sed -E 's/.*\"id\":\"(job_[a-z0-9]+)\".*/\\1/')
     for i in {1..30}; do j=\$(curl -s -H 'MES-Version: 0.1' \"http://127.0.0.1:17630/mes/v0/jobs/\$id?wait=10\")
       echo \"\$j\" | grep -qE '\"state\":\"(holding|purged)\"' && break; done; echo \"\$j\""
}
up() { g "curl -s -H 'MES-Version: 0.1' -X POST http://127.0.0.1:17630/mes/v0/uploads -H 'Content-Type: image/png' --data-binary @\$HOME/starter/$1 | sed -E 's/.*\"upload_id\":\"([^\"]+)\".*/\\1/'" }
I=$(up image.png); M=$(up mask.png)
job '{"operation":"image.fill","inputs":{"image":{"upload":"'$I'"},"mask":{"upload":"'$M'"},"prompt":"a bright red apple"},"params":{"seed":3}}' > "$OUT/fill-guest.json"
check "  a Fill with a prompt runs on LaMa on the guest's GPU, and warns prompt_ignored" python3 -c "
import json; j = json.load(open('$OUT/fill-guest.json')); assert j['outcome'] == 'succeeded', j.get('error')
assert j['result']['provenance']['model']['id'] == 'lama-inpaint' and 'prompt_ignored' in [w['code'] for w in j['warnings']], j"

# 5. The link, with Gaea not running.
g "osascript -e 'tell application \"Gaea\" to quit'; for i in {1..30}; do pgrep -x Gaea >/dev/null || break; sleep 1; done"
check "Gaea has quit" g '! pgrep -x Gaea'
g 'open gaea://starter'
check "the link starts Gaea" g "for i in {1..60}; do $CLI status >/dev/null 2>&1 && break; sleep 1; done; $CLI status | head -2"
check "  on Get Started, though it has a plugin now" wait_log "$STARTER" 2
check "  the window is there" ui cold

# 6. The link, with Gaea running headless.
g "osascript -e 'tell application \"Gaea\" to quit'; for i in {1..30}; do pgrep -x Gaea >/dev/null || break; sleep 1; done"
g "nohup /Applications/Gaea.app/Contents/MacOS/Gaea --headless > ~/gaea-headless.log 2>&1 &"
check "headless Gaea serves, with the plugin" g "for i in {1..60}; do $CLI status >/dev/null 2>&1 && break; sleep 1; done; $CLI plugins | grep -q com.xocialize.gaea.forge"
starts=$(log_count 'gaea [0-9.]* starting')
g 'open gaea://starter'
check "the link starts a second copy of Gaea" g 'for i in {1..30}; do [[ $(pgrep -x Gaea | wc -l) -ge 2 ]] && break; sleep 1; done; pgrep -lx Gaea; [[ $(pgrep -x Gaea | wc -l) -eq 2 ]]'
check "  which shows the commands to run, and no Get Started" ui second
check "  and started no server in the running one's folder" same $(log_count 'gaea [0-9.]* starting') $starts
check "  the headless server still answers, with its plugin" g "$CLI plugins | grep -q com.xocialize.gaea.forge"
g "$CLI status; echo; $CLI logs -n 60" > "$OUT/status-headless.txt" 2>&1
g 'pkill -x Gaea; true'

mkdir -p "$OUT/screens"
g 'tar -C ~/starter -czf - get-started.png after-add.png already-running.png 2>/dev/null' | tar -xzf - -C "$OUT/screens" 2>/dev/null
ls "$OUT/screens" >> "$LOG" 2>&1

say ""
say "$pass passed, $fail failed"
(( fail == 0 ))
