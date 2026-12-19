#!/usr/bin/env bash
set -uo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
test_root="$(mktemp -d "${TMPDIR:-/tmp}/slopstop-test.XXXXXX")"
trap 'rm -rf "$test_root"' EXIT
bin="$test_root/bin"; mkdir -p "$bin"
runner="$root/scripts/slopstop"
fail_test() { echo "FAIL: $1" >&2; exit 1; }
run_scan() { (PATH="$bin:$PATH" HOME="$test_root/home" SLOPSTOP_WIDTH="${SLOPSTOP_WIDTH:-100}" "$runner" "$@"); }
make_stub() { local name="$1" body="$2"; printf '%s\n' '#!/usr/bin/env bash' "$body" >"$bin/$name"; chmod +x "$bin/$name"; }
make_stub uname 'echo Darwin'
make_stub id 'echo developer'
make_stub sleep 'exit 0'
ps_stub='fixture="$FAKE_PS_OUTPUT"
start="12:00:00"
if [[ "$1" == -ww ]]; then
  fixture="${FAKE_PS_RECHECK:-$fixture}"
  if [[ -n "${FAKE_PS_AFTER_PARENT:-}" && -s "$FAKE_STOP_CALLS" ]]; then
    fixture="$FAKE_PS_AFTER_PARENT"
  fi
  start="${FAKE_PS_RECHECK_START:-$start}"
fi
while read -r user pid ppid elapsed cpu rss command_line; do
  tty="??"
  [[ "$pid" == "${FAKE_PS_TTY_PID:-}" ]] && tty="${FAKE_PS_TTY:-??}"
  printf "%s %s %s %s %s %s %s Mon Dec 14 %s 2026 %s\n" "$user" "$pid" "$ppid" "$tty" "$elapsed" "$cpu" "$rss" "$start" "$command_line"
done < "$fixture"'
make_stub ps "$ps_stub"
make_stub osascript 'printf x >>"$FAKE_OSASCRIPT_CALLS"; [[ -n "${FAKE_OSASCRIPT_FAIL:-}" ]] && exit 1; cat "$FAKE_OSASCRIPT_OUTPUT"; if [[ -n "${FAKE_OSASCRIPT_HANG:-}" ]]; then printf "%s\n" "$$" >"$FAKE_OSASCRIPT_HANG"; exec /bin/sleep 30; fi'
make_stub kill 'exit 0'
make_stub colima 'case "$1 $2" in "status --json") cat "$FAKE_COLIMA_STATUS" ;; esac; case "$1" in stop) echo stopped >>"$FAKE_COLIMA_CALLS" ;; esac'
make_stub docker 'if [[ "$1" == --context ]]; then [[ -n "${FAKE_DOCKER_FAILURE:-}" ]] && exit 1; cat "$FAKE_CONTAINERS"; else cat "$FAKE_GLOBAL_CONTAINERS"; fi'
make_stub nerdctl '
addr=""; ns=""
while (($# > 0)); do
  case "$1" in
    --address) addr="$2"; shift 2 ;;
    --namespace) ns="$2"; shift 2 ;;
    ps) shift; break ;;
    *) shift ;;
  esac
done
[[ "$addr" == unix://* ]] || exit 2
if [[ "$ns" == k8s.io ]]; then
  [[ -n "${FAKE_NERDCTL_K8S_FAIL:-}" ]] && exit 1
  cat "$FAKE_K8S_CONTAINERS"
  exit 0
fi
cat "$FAKE_CONTAINERS"
'
make_stub gradle 'case "$1" in --status) cat "$FAKE_GRADLE_STATUS" ;; --stop) echo stopped >>"$FAKE_GRADLE_CALLS" ;; esac'
make_stub mvnd 'case "$1" in --status) cat "$FAKE_MVND_STATUS" ;; --stop) echo stopped >>"$FAKE_MVND_CALLS" ;; esac'
make_stub launchctl 'cat "$FAKE_LAUNCHCTL_LIST"'
export FAKE_PS_OUTPUT="$test_root/ps"
export FAKE_OSASCRIPT_CALLS="$test_root/osascript-calls"
export FAKE_OSASCRIPT_OUTPUT="$test_root/osascript-output"
export FAKE_COLIMA_STATUS="$test_root/colima-status"
export FAKE_COLIMA_CALLS="$test_root/colima-calls"
export FAKE_CONTAINERS="$test_root/containers"
export FAKE_K8S_CONTAINERS="$test_root/k8s-containers"
export FAKE_GLOBAL_CONTAINERS="$test_root/global-containers"
export FAKE_GRADLE_STATUS="$test_root/gradle-status"
export FAKE_GRADLE_CALLS="$test_root/gradle-calls"
export FAKE_MVND_STATUS="$test_root/mvnd-status"
export FAKE_MVND_CALLS="$test_root/mvnd-calls"
export FAKE_LAUNCHCTL_LIST="$test_root/launchctl-list"
printf '%s\n' 'PID	Status	Label' >"$FAKE_LAUNCHCTL_LIST"
printf '%s\n' '{"status":"Running","runtime":"docker","docker_socket":"unix:///Users/test/.colima/default/docker.sock"}' >"$FAKE_COLIMA_STATUS"
: >"$FAKE_CONTAINERS"; : >"$FAKE_COLIMA_CALLS"; : >"$FAKE_K8S_CONTAINERS"
: >"$FAKE_OSASCRIPT_CALLS"; : >"$FAKE_OSASCRIPT_OUTPUT"
: >"$FAKE_GRADLE_CALLS"; : >"$FAKE_MVND_CALLS"
printf '%s\n' 'No Gradle daemons are running.' >"$FAKE_GRADLE_STATUS"
printf '%s\n' 'No daemons are running.' >"$FAKE_MVND_STATUS"
printf '%s\n' global-container >"$FAKE_GLOBAL_CONTAINERS"

printf '%s\n' \
  'developer  101  1  07:59:59  1.0  200000 /usr/local/bin/node /project with spaces/vite --host' \
  'other      102  1  2-00:00:00 50.0 400000 /usr/bin/kernel_task' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'Safe to stop'* && "$output" == *'--stop-safe'* && "$output" == *'Colima'* ]] || fail_test 'empty Colima was not safe'
[[ "$output" == *'Running; no active containers'* ]] || fail_test 'Colima reason missing'
[[ "$output" != *'vite'* ]] || fail_test 'young process was reviewed'
[[ "$output" != *'SAFE TO STOP'* && "$output" != *'NEEDS REVIEW'* ]] || fail_test 'ALL CAPS section headers still present'
[[ "$output" != *'None.'* ]] || fail_test 'old None. empty marker still present'

narrow_output="$(SLOPSTOP_WIDTH=33 run_scan)"
[[ "$narrow_output" == *$'\nColima\n'* || "$narrow_output" == *'Colima'* ]] || fail_test 'narrow layout missing Colima'
# Must keep a recognizable prefix of the safety reason (not any unrelated "...").
[[ "$narrow_output" == *'Running; no active containers'* || "$narrow_output" == *'Running; no active cont...'* || "$narrow_output" == *'Running; no active'* ]] || fail_test 'narrow layout lost safety reason'
while IFS= read -r line; do
	((${#line} <= 33)) || fail_test "narrow output overflowed: ${#line} <$line>"
done <<<"$narrow_output"

for width in 80 100 120; do
	boundary_output="$(SLOPSTOP_WIDTH="$width" run_scan)"
	[[ "$boundary_output" == *'Colima'* && "$boundary_output" == *'Running; no active containers'* ]] || fail_test "width $width missing Colima row"
done

printf '%s\n' '{"status":"Stopped","runtime":"docker"}' >"$FAKE_COLIMA_STATUS"
output="$(run_scan)"
[[ "$output" == *$'Safe to stop\n(none)'* ]] || fail_test 'stopped Colima was reported safe'

printf '%s\n' '{"status":"Starting","runtime":"docker"}' >"$FAKE_COLIMA_STATUS"
: >"$FAKE_CONTAINERS"
output="$(run_scan)"
[[ "$output" == *$'Safe to stop\n(none)'* ]] || fail_test 'Starting Colima was reported safe'

# Some Colima versions omit the status field on successful running output.
# Missing status + empty containers must still be safe; only explicit non-Running fails.
printf '%s\n' '{"runtime":"docker","docker_socket":"unix:///Users/test/.colima/default/docker.sock"}' >"$FAKE_COLIMA_STATUS"
: >"$FAKE_CONTAINERS"
output="$(run_scan)"
[[ "$output" == *'Colima'* && "$output" == *'Running; no active containers'* ]] || fail_test 'Colima without status field was not safe'

printf '%s\n' '{"status":"Running","runtime":"docker","kubernetes":true}' >"$FAKE_COLIMA_STATUS"
: >"$FAKE_CONTAINERS"
output="$(run_scan)"
[[ "$output" == *$'Safe to stop\n(none)'* ]] || fail_test 'Kubernetes-enabled Colima was reported safe'

printf '%s\n' '{"status":"Running","runtime":"docker+k3s"}' >"$FAKE_COLIMA_STATUS"
: >"$FAKE_CONTAINERS"
output="$(run_scan)"
[[ "$output" == *$'Safe to stop\n(none)'* ]] || fail_test 'docker+k3s Colima was reported safe'

printf '%s\n' '{"status":"Running","runtime":"docker"}' >"$FAKE_COLIMA_STATUS"

make_stub uname 'echo Linux'
set +e
output="$(run_scan 2>&1)"; exit_status=$?
set -e
[[ "$exit_status" -ne 0 && "$output" == *'supports macOS only'* ]] || fail_test 'unsupported platform was accepted'
[[ "$output" == *'open an issue or discussion at https://github.com/ejboy/agent-scripts'* ]] || fail_test 'unsupported platform message omitted support path'
make_stub uname 'echo Darwin'

printf '%s\n' container-1 >"$FAKE_CONTAINERS"
output="$(run_scan)"
[[ "$output" != *'Running; no active containers'* ]] || fail_test 'active Colima container was safe'
: >"$FAKE_CONTAINERS"
output="$(FAKE_DOCKER_FAILURE=1 run_scan)"
[[ "$output" == *$'Safe to stop\n(none)'* ]] || fail_test 'runtime query failure was reported safe'
unset FAKE_DOCKER_FAILURE

printf '%s\n' '{"status":"Running","runtime":"containerd","profile":"default"}' >"$FAKE_COLIMA_STATUS"
: >"$FAKE_CONTAINERS"; : >"$FAKE_K8S_CONTAINERS"
output="$(run_scan)"
[[ "$output" == *'Colima'* && "$output" == *'Running; no active containers'* ]] || fail_test 'containerd Colima was not queried'

export FAKE_NERDCTL_K8S_FAIL=1
output="$(run_scan)"
[[ "$output" == *$'Safe to stop\n(none)'* ]] || fail_test 'k8s.io nerdctl failure still reported Colima safe'
unset FAKE_NERDCTL_K8S_FAIL

printf '%s\n' 'k8s-pod-container' >"$FAKE_K8S_CONTAINERS"
: >"$FAKE_CONTAINERS"
output="$(run_scan)"
[[ "$output" == *$'Safe to stop\n(none)'* ]] || fail_test 'k8s.io containers still reported Colima safe'
: >"$FAKE_K8S_CONTAINERS"

printf '%s\n' '{"status":"Running","runtime":"unknown"}' >"$FAKE_COLIMA_STATUS"
output="$(run_scan)"
[[ "$output" == *$'Safe to stop\n(none)'* ]] || fail_test 'unknown Colima runtime was reported safe'
printf '%s\n' '{"status":"Running","runtime":"docker"}' >"$FAKE_COLIMA_STATUS"
rm -f "$bin/colima"
output="$(run_scan)"
[[ "$output" == *$'Safe to stop\n(none)'* ]] || fail_test 'unavailable Colima was not skipped'

: >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *$'Safe to stop\n(none)'* && "$output" == *$'Needs review\n(none)'* ]] || fail_test 'empty scan was not reported cleanly'
[[ ! -s "$FAKE_COLIMA_CALLS" ]] || fail_test 'read-only scan changed fixture state'

printf '%s\n' \
  "developer  200  1  10:00:00  8.2  420000 /opt/opencode opencode --serve --workspace '/project with spaces'" \
  'developer  201  1  30:00 25.0  100000 /opt/opencode opencode --serve' \
  'developer  202  1  2-00:00:00 1.0 3000000 /usr/bin/java org.gradle.launcher.daemon.bootstrap.GradleDaemon' \
  'developer  203  1  10-00:00:00 19.9 100000 /usr/bin/node mystery' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'opencode'* && "$output" == *'pid 200'* ]] || fail_test 'old OpenCode was not reviewed with pid in details'
[[ "$output" == *'elevated CPU'* ]] || fail_test 'CPU review missing elevated-CPU detail'
[[ "$output" != *'pid 201'* ]] || fail_test 'young high CPU OpenCode was reviewed'
[[ "$output" == *'java'* && "$output" == *'pid 202'* ]] || fail_test 'high-memory Gradle was not reviewed'
[[ "$output" == *'old developer process ≥100 MiB'* ]] || fail_test 'memory review missing detail'
[[ "$output" != *'pid 203'* && "$output" != *'kernel_task'* ]] || fail_test 'unrecognized/system process was reviewed'

printf '%s\n' \
  'developer  220  1  08:00:00  0.0  102400 /opt/bin/codex' \
  'developer  221  1  08:00:00  0.0  102400 /Users/dev/.local/bin/claude' \
  'developer  222  1  08:00:00  0.0  102400 /opt/bin/opencode' \
  'developer  223  1  08:00:00  0.0  102400 /opt/bin/node /opt/lib/node_modules/@openai/codex/bin/codex.js' \
  'developer  224  1  08:00:00  0.0  102400 /opt/bin/bun /opt/lib/node_modules/@anthropic-ai/claude-code/cli.js --resume' \
  'developer  225  1  08:00:00  0.0  102400 /opt/bin/vite' \
  'developer  226  1  08:00:00  0.0  102399 /opt/bin/codex' \
  'developer  227  1  07:59:59  0.0  102400 /opt/bin/claude' \
  'developer  228  1  08:00:00  0.0  102400 /opt/bin/unknown-worker' \
  'developer  229  1  08:00:00  0.0  102400 /opt/bin/node server.js codex claude /opt/lib/node_modules/@openai/codex/bin/codex.js' \
  'other      230  1  08:00:00  0.0  102400 /opt/bin/claude' \
  'developer  231  1  08:00:00  0.0  102400 /opt/bin/claude-helper' >"$FAKE_PS_OUTPUT"
output="$(run_scan --stop-safe)"
for pid in 220 221 222 223 224 225; do
	[[ "$output" == *"pid $pid"* ]] || fail_test "old quiet developer process pid $pid was not reviewed"
done
for pid in 226 227 228 229 230 231; do
	[[ "$output" != *"pid $pid"* ]] || fail_test "below-threshold or unrelated process pid $pid was reviewed"
done
[[ "$output" == *'old developer process ≥100 MiB'* && "$output" != *'Stopped'* ]] || fail_test 'old developer processes were not review-only'

: >"$FAKE_OSASCRIPT_CALLS"
printf '%s\n' $'/dev/ttys999\tunrelated — zsh' $'/dev/ttys006\tagent-scripts — codex' >"$FAKE_OSASCRIPT_OUTPUT"
output="$(FAKE_PS_TTY_PID=220 FAKE_PS_TTY=ttys006 SLOPSTOP_WIDTH=120 run_scan)"
[[ "$output" == *'terminal: agent-scripts — codex'* ]] || fail_test 'Terminal label missing from Codex review'
[[ "$(wc -c <"$FAKE_OSASCRIPT_CALLS")" -eq 1 ]] || fail_test 'Terminal was not queried once'

: >"$FAKE_OSASCRIPT_CALLS"
output="$(FAKE_PS_TTY_PID=223 FAKE_PS_TTY=ttys006 SLOPSTOP_WIDTH=120 run_scan)"
[[ "$output" == *'terminal: agent-scripts — codex'* ]] || fail_test 'Terminal label missing from packaged Codex review'

: >"$FAKE_OSASCRIPT_CALLS"
output="$(run_scan)"
[[ "$output" != *'terminal:'* && ! -s "$FAKE_OSASCRIPT_CALLS" ]] || fail_test 'detached agents triggered Terminal lookup'

: >"$FAKE_OSASCRIPT_CALLS"
output="$(FAKE_OSASCRIPT_FAIL=1 FAKE_PS_TTY_PID=220 FAKE_PS_TTY=ttys006 run_scan 2>&1)"
[[ "$output" != *'terminal:'* && "$output" != *'osascript'* ]] || fail_test 'Terminal query failure was not quiet'

timeout_start=$SECONDS
output="$(FAKE_OSASCRIPT_HANG="$test_root/query-pid" FAKE_PS_TTY_PID=220 FAKE_PS_TTY=ttys006 run_scan 2>&1)"
((SECONDS - timeout_start < 10)) || fail_test 'Terminal lookup exceeded timeout budget'
[[ "$output" == *'pid 220'* && "$output" != *'terminal:'* && "$output" != *'Killed'* ]] || fail_test 'Terminal timeout leaked partial labels or hid report'
query_pid="$(cat "$test_root/query-pid")"
if kill -0 "$query_pid" 2>/dev/null; then
	fail_test 'timed-out Terminal query was left running'
fi

printf '%s\n' 'developer  210  1  10:00:00  4.9  100000 /opt/opencode opencode --serve' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" != *'pid 210'* ]] || fail_test 'below-threshold CPU was reviewed'

printf '%s\n' 'developer  211  1  01:30:00  20.0  100000 /opt/opencode opencode --serve' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 211'* ]] || fail_test 'high-CPU threshold case was not reviewed'
printf '%s\n' 'developer  211  1  01:30:00  19.9  100000 /opt/opencode opencode --serve' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" != *'pid 211'* ]] || fail_test 'just-below high-CPU threshold was reviewed'

printf '%s\n' \
  'developer  301  1  10:00:00  8.0  100000 /opt/opencode opencode --serve' \
  'developer  302  1  10:00:00  8.0  100000 /usr/local/bin/bun run opencode --serve' \
  'developer  303  1  10:00:00  8.0  100000 /usr/bin/java org.gradle.launcher.daemon.bootstrap.GradleDaemon' \
  'developer  304  1  10:00:00  8.0  100000 /usr/bin/java org.jetbrains.kotlin.daemon.KotlinCompileDaemon' \
  'developer  305  1  10:00:00  8.0  100000 /opt/homebrew/bin/mvnd --status' \
  'developer  306  1  10:00:00  8.0  100000 /usr/local/bin/vite --host' \
  'developer  307  1  10:00:00  8.0  100000 /usr/local/bin/node /proj/node_modules/vite/bin/vite.js --host' \
  'developer  308  1  10:00:00  8.0  100000 /usr/local/bin/next dev' \
  'developer  309  1  10:00:00  8.0  100000 /usr/local/bin/node /proj/node_modules/next/dist/bin/next dev' \
  'developer  310  1  10:00:00  8.0  100000 /usr/local/bin/webpack serve' \
  'developer  311  1  10:00:00  8.0  100000 /usr/local/bin/nodemon server.js' \
  'developer  312  1  10:00:00  0.0  100000 /usr/bin/python3 -m http.server 8000' \
  'developer  313  1  10:00:00  8.0  100000 /usr/local/go/bin/go run ./cmd/api' \
  'developer  314  1  10:00:00  8.0  100000 /usr/local/bin/air' \
  'developer  315  1  10:00:00  8.0  100000 /Users/dev/.cargo/bin/cargo-watch -x run' \
  'developer  316  1  10:00:00  8.0  100000 /usr/local/bin/cargo watch -x test' \
  'developer  317  1  10:00:00  8.0  100000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --remote-debugging-port=9222' >"$FAKE_PS_OUTPUT"
rm -f "$bin/colima"
output="$(run_scan)"
for pid in 301 302 303 304 305 306 307 308 309 310 311 312 313 314 315 316 317; do
	[[ "$output" == *"pid $pid"* ]] || fail_test "recognition family pid $pid was not reviewed"
done
[[ "$output" == *'detached debug browser'* ]] || fail_test 'debug Chrome missing review reason'
[[ "$output" == *'old dev server; port 8000'* ]] || fail_test 'python http.server missing age-only review reason'

# python -m http.server: age ≥8h only (idle OK); port from args or default 8000.
printf '%s\n' \
  'developer  318  1  10:00:00  0.0  5000 /usr/bin/python3 -m http.server' \
  'developer  319  1  10:00:00  0.1  5000 /usr/bin/python -m http.server --bind 127.0.0.1 8080' \
  'developer  320  1  07:59:59  0.0  5000 /usr/bin/python3 -m http.server 8000' \
  'developer  321  1  01:30:00 25.0  5000 /usr/bin/python3 -m http.server 9000' \
  'developer  322  1  10:00:00  0.0  5000 /usr/bin/python3 app.py' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 318'* && "$output" == *'old dev server; port 8000'* ]] || fail_test 'idle default-port http.server not reviewed'
[[ "$output" == *'pid 319'* && "$output" == *'old dev server; port 8080'* ]] || fail_test 'idle explicit-port http.server not reviewed'
[[ "$output" != *'pid 320'* ]] || fail_test 'just-under-8h http.server was reviewed'
[[ "$output" != *'pid 321'* ]] || fail_test 'young high-CPU http.server was reviewed (age-only gate)'
[[ "$output" != *'pid 322'* ]] || fail_test 'generic python app was reviewed as http.server'

printf '%s\n' \
  'developer  3401  1  10:00:00  0.0  5000 /usr/bin/python3.13 -u -m http.server 8081' \
  'developer  3402  1  10:00:00  0.0  5000 /usr/local/bin/node worker.js python -m http.server' \
  'developer  3403  1  10:00:00  0.0  5000 /usr/bin/python3 app.py -m http.server' \
  'developer  3404  1  10:00:00  0.0  5000 /usr/bin/python3 -m http.server_custom' \
  'developer  3405  1  10:00:00  0.0  150000 /usr/local/bin/node /workspace/opencode/worker.js' \
  'developer  3406  1  10:00:00  0.0  150000 /usr/local/bin/bun run worker.js opencode' \
  'developer  3407  1  10:00:00  40.0  150000 /usr/libexec/python3 -m http.server' \
  'developer  3408  1  10:00:00  40.0  150000 /Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Helper --type=renderer --user-data-dir=/tmp/opencode/vite' \
  'developer  3409  1  10:00:00  40.0  150000 /usr/libexec/node /workspace/vite/server.js' \
  'developer  3410  1  10:00:00  40.0  150000 /Applications/Chromium.app/Contents/Frameworks/Chromium Helper -m http.server' \
  'developer  3411  1  10:00:00  40.0  150000 /Applications/Docker.app/Contents/MacOS/com.docker.backend -m http.server' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 3401'* && "$output" == *'old dev server; port 8081'* ]] || fail_test 'versioned Python with an interpreter flag was not reviewed'
for pid in 3402 3403 3404 3405 3406 3407 3408 3409 3410 3411; do
	[[ "$output" != *"pid $pid"* ]] || fail_test "unrelated or excluded workload pid $pid was reviewed"
done

printf '%s\n' \
  'developer  323  1  08:00:00  0.0  524288 /usr/local/bin/limactl hostagent --pidfile /tmp/lima.pid default' \
  'developer  324  1  08:00:00  0.0  524287 /usr/local/bin/limactl hostagent default' \
  'developer  325  1  10:00:00  0.0  5000 /usr/local/bin/limactl list' \
  'developer  326  1  10:00:00  0.0  5000 /bin/bash -c limactl hostagent default' \
  'other      327  1  10:00:00  40.0  5000 /usr/local/bin/limactl hostagent default' \
  'developer  328  1  07:59:59  0.0  524288 /usr/local/bin/limactl hostagent young' \
  'developer  329  1  08:00:00  5.0  5000 /usr/local/bin/limactl hostagent busy' \
  'developer  339  1  01:00:00 20.0  5000 /usr/local/bin/limactl hostagent hot' \
  'developer  338  1  01:00:00 19.9  5000 /usr/local/bin/limactl hostagent quiet' >"$FAKE_PS_OUTPUT"
output="$(run_scan --stop-safe)"
[[ "$output" == *'Lima'* && "$output" == *'pid 323'* && "$output" == *'host agent; inspect: limactl list'* ]] || fail_test 'old large Lima host agent was not reviewed'
for pid in 329 339; do
	[[ "$output" == *"pid $pid"* ]] || fail_test "busy Lima host agent pid $pid was not reviewed"
done
for pid in 324 325 326 327 328 338; do
	[[ "$output" != *"pid $pid"* ]] || fail_test "unrelated Lima fixture pid $pid was reviewed"
done
[[ "$output" != *'Stopped Lima'* ]] || fail_test 'Lima host agent was stopped automatically'

printf '%s\n' \
  'developer  330  1  01:22  0.1  217244 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --remote-debugging-port=9222 --headless=new' \
  'developer  331  1  10:00:00 90.0 100000 /Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/Google Chrome Helper --type=renderer' \
  'developer  332  1  10:00:00 90.0 400000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome' \
  'developer  333  1  01:22  0.0  1020 /bin/bash -c /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --remote-debugging-port=9222' \
  'developer  335  1  10:00:00  0.1  100000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --remote-debugging-port=9222' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 330'* && "$output" == *'detached debug browser'* ]] || fail_test 'young idle debug Chrome was not reviewed'
[[ "$output" == *'pid 335'* ]] || fail_test 'remote-debugging-only Chrome was not reviewed'
[[ "$output" != *'pid 332'* ]] || fail_test 'high-CPU interactive Chrome was reviewed'
[[ "$output" != *'pid 331'* ]] || fail_test 'high-CPU Chrome Helper was reviewed'
[[ "$output" != *'pid 333'* ]] || fail_test 'bash wrapper mentioning Chrome path was reviewed'

printf '%s\n' \
  'developer  601  1  03:00:00  0.0  20000 /usr/local/bin/node /usr/local/lib/node_modules/@playwright/cli/node_modules/playwright-core/lib/entry/cliDaemon.js pvr-home' \
  'developer  602  601  03:00:00  0.0  20000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --remote-debugging-pipe --disable-edgeupdater --disable-features=EdgeFeature' \
  'developer  603  602  03:00:00  0.0  20000 /Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Helper --type=renderer' \
  'developer  604  605  00:30  0.0  20000 chrome-devtools-mcp' \
  'developer  605  1  00:30  0.0  20000 npm exec chrome-devtools-mcp@latest --autoConnect' \
  'other      606  1  00:30  0.0  20000 chrome-devtools-mcp' \
  'developer  607  1  03:00:00  0.0  20000 /usr/local/bin/node /project/node_modules/playwright-core/lib/entry/cliDaemon.js standalone' \
  'developer  608  1  03:00:00  0.0  20000 /usr/local/bin/node /project/app.js /project/node_modules/@playwright/cli/node_modules/playwright-core/lib/entry/cliDaemon.js unrelated' \
  'developer  609  1  00:30  0.0  20000 /usr/local/bin/node /project/node_modules/chrome-devtools-mcp/out/Default/gen/src/bin/chrome-devtools-mcp.js --autoConnect' \
  'developer  610  1  00:30  0.0  20000 /usr/local/bin/node /project/app.js /project/node_modules/chrome-devtools-mcp/out/Default/gen/src/bin/chrome-devtools-mcp.js' \
  'developer  611  1  00:30  0.0  20000 /usr/local/bin/node --require=/project/node_modules/playwright-core/lib/entry/cliDaemon.js /project/app.js' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
review_output="${output#*Needs review}"
[[ "$review_output" == *Playwright* && "$review_output" == *'pid 601'* && "$review_output" == *'pvr-home'* ]] || fail_test 'Playwright session daemon missing from review'
[[ "$review_output" =~ Chrome[[:space:]]+pid\ 602 && "$review_output" == *'detached debug browser'* ]] || fail_test 'Playwright Chrome missing or mislabeled in review'
[[ "$review_output" == *'pid 604'* && "$review_output" == *'browser automation server'* ]] || fail_test 'Chrome DevTools MCP server missing from review'
[[ "$output" != *'pid 603'* && "$output" != *'pid 605'* && "$output" != *'pid 606'* ]] || fail_test 'browser helper, npm wrapper, or other user was reported'
[[ "$review_output" =~ Playwright[[:space:]]+pid\ 607.*session\ standalone ]] || fail_test 'standalone hoisted Playwright daemon missing from review'
[[ "$review_output" =~ Chrome\ DevTools\ MCP[[:space:]]+pid\ 609 ]] || fail_test 'direct Node DevTools MCP server missing from review'
[[ "$output" != *'pid 608'* && "$output" != *'pid 610'* && "$output" != *'pid 611'* ]] || fail_test 'unrelated Node process mentioning an automation entrypoint was reported'

# launchctl kill-hint detection (PVR Labs launch-browser labels only).
printf '%s\n' \
  'PID	Status	Label' \
  '300	0	xyz.pvrlabs.browser.44498.10298' >"$FAKE_LAUNCHCTL_LIST"
printf '%s\n' \
  'developer  340  300  10:00:00  0.1  100000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --remote-debugging-port=9222' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 340'* && "$output" == *'kill: launchctl remove xyz.pvrlabs.browser.44498.10298'* ]] || fail_test 'wrapper-parent launch-browser Chrome missing kill hint'

printf '%s\n' \
  'PID	Status	Label' \
  '350	0	xyz.pvrlabs.browser.555.111' >"$FAKE_LAUNCHCTL_LIST"
printf '%s\n' \
  'developer  350  1  10:00:00  0.1  100000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --remote-debugging-port=9222' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 350'* && "$output" == *'kill: launchctl remove xyz.pvrlabs.browser.555.111'* ]] || fail_test 'direct-job launch-browser Chrome missing kill hint'

printf '%s\n' \
  'PID	Status	Label' \
  '360	0	com.example.browser' >"$FAKE_LAUNCHCTL_LIST"
printf '%s\n' \
  'developer  360  1  10:00:00  0.1  100000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --remote-debugging-port=9222' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 360'* && "$output" != *'launchctl remove'* ]] || fail_test 'unrelated launchd label produced kill hint'

printf '%s\n' \
  'PID	Status	Label' \
  '300	0	xyz.pvrlabs.browser.44498.10298; rm -rf /' >"$FAKE_LAUNCHCTL_LIST"
printf '%s\n' \
  'developer  370  300  10:00:00  0.1  100000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --remote-debugging-port=9222' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 370'* && "$output" != *'launchctl remove'* ]] || fail_test 'invalid launch-browser label produced kill hint'

printf '%s\n' 'PID	Status	Label' >"$FAKE_LAUNCHCTL_LIST"
printf '%s\n' \
  'developer  380  1  10:00:00  0.1  100000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --remote-debugging-port=9222' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 380'* && "$output" != *'launchctl remove'* ]] || fail_test 'no matching launchctl job produced kill hint'

# Narrow/normal widths render the kill hint without overflow.
printf '%s\n' \
  'PID	Status	Label' \
  '300	0	xyz.pvrlabs.browser.44498.10298' >"$FAKE_LAUNCHCTL_LIST"
printf '%s\n' \
  'developer  340  300  10:00:00  0.1  100000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --remote-debugging-port=9222' >"$FAKE_PS_OUTPUT"
for width in 20 33; do
	width_output="$(SLOPSTOP_WIDTH="$width" run_scan)"
	while IFS= read -r line; do
		((${#line} <= width)) || fail_test "narrow launchctl output overflowed at $width: ${#line} <$line>"
	done <<<"$width_output"
	[[ "$width_output" == *'kill: launchctl'* ]] || fail_test "narrow launchctl hint missing at width $width"
done
width_output="$(SLOPSTOP_WIDTH=100 run_scan)"
[[ "$width_output" == *'kill: launchctl remove xyz.pvrlabs.browser.44498.10298'* ]] || fail_test 'full launchctl label not shown at normal width'

printf '%s\n' \
  'developer  401  1  10:00:00 19.9 100000 /usr/bin/java -jar app.jar' \
  'developer  402  1  10:00:00 19.9 100000 /usr/local/bin/node server.js' \
  'developer  403  1  10:00:00 19.9 100000 /usr/local/bin/bun run index.ts' \
  'developer  404  1  10:00:00 19.9 100000 /usr/bin/python3 app.py' \
  'developer  406  1  10:00:00 90.0 100000 /usr/bin/kernel_task' \
  'developer  407  1  10:00:00 90.0 100000 /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer' \
  'other      409  1  10:00:00 90.0 400000 /opt/opencode opencode --serve' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
for pid in 401 402 403 404 406 407 409; do
	[[ "$output" != *"pid $pid"* ]] || fail_test "generic/system/other-user pid $pid was incorrectly reviewed"
done
[[ "$output" == *$'Needs review\n(none)'* ]] || fail_test 'expected empty review for negative recognition fixtures'

printf '%s\n' \
  'developer  540  1  08:00:00  0.0  1048576 /opt/tools/unknown-worker' \
  'developer  541  1  08:00:00  0.0  1048575 /opt/tools/small-worker' \
  'developer  542  1  07:59:59  0.0  1048576 /opt/tools/young-worker' \
  'other      543  1  08:00:00  0.0  1048576 /opt/tools/other-worker' \
  'developer  544  1  08:00:00  0.0  1048576 /usr/libexec/system-worker' \
  'developer  545  1  08:00:00  0.0  1048576 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome' \
  'developer  546  1  08:00:00  0.0  1048576 qemu-system-x86_64 -machine q35' \
  'developer  547  1  08:00:00  0.0  1048576 /Applications/Docker.app/Contents/MacOS/com.docker.backend' >"$FAKE_PS_OUTPUT"
output="$(run_scan --stop-safe)"
[[ "$output" == *'pid 540'* && "$output" == *'old high-memory process'* ]] || fail_test 'generic memory threshold missing distinct reason'
for pid in 541 542 543 544 545 546 547; do
	[[ "$output" != *"pid $pid"* ]] || fail_test "generic memory fallback incorrectly reviewed pid $pid"
done
[[ "$output" != *'Stopped'* ]] || fail_test 'generic high-memory process was stopped'

# Generic old/high-CPU fallback: unknown current-user processes, ≥8h, CPU ≥20%.
printf '%s\n' \
  'developer  501  1  10:00:00  35.0  100000 /opt/tools/unknown-worker --serve' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 501'* ]] || fail_test 'generic old high-CPU process missing pid'
[[ "$output" == *'unknown-worker'* ]] || fail_test 'generic old high-CPU process missing name'
[[ "$output" == *'old high-CPU process'* ]] || fail_test 'generic old high-CPU process missing reason'

printf '%s\n' \
  'developer  502  1  08:00:00  20.0  100000 /opt/tools/exact-threshold-worker' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 502'* && "$output" == *'old high-CPU process'* ]] || fail_test 'exact generic threshold was not reviewed'

printf '%s\n' \
  'developer  503  1  02:00:00  35.0  100000 /opt/tools/young-worker' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" != *'pid 503'* ]] || fail_test 'too-young generic process was reviewed'

printf '%s\n' \
  'developer  504  1  10:00:00  19.9  100000 /opt/tools/quiet-worker' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" != *'pid 504'* ]] || fail_test 'below-CPU-threshold generic process was reviewed'

printf '%s\n' \
  'other  505  1  10:00:00  80.0  100000 /opt/tools/other-user-worker' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" != *'pid 505'* ]] || fail_test 'other-user generic process was reviewed'

printf '%s\n' \
  'developer  506  1  2-00:00:00  80.0  100000 kernel_task' \
  'developer  507  1  2-00:00:00  40.0  100000 /System/Library/CoreServices/system-worker' \
  'developer  508  1  2-00:00:00  30.0  100000 /usr/libexec/example-service' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
for pid in 506 507 508; do
	[[ "$output" != *"pid $pid"* ]] || fail_test "obvious system process pid $pid was reviewed"
done

printf '%s\n' \
  'developer  509  1  02:00:00  20.0  100000 /usr/local/bin/node /project/vite --host' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 509'* && "$output" == *'elevated CPU'* ]] || fail_test 'allowlisted one-hour CPU rule regressed'

printf '%s\n' \
  'developer  510  1  02:00:00  20.0  100000 /opt/tools/unknown-worker' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" != *'pid 510'* ]] || fail_test 'unrecognized young process matched generic fallback'

printf '%s\n' \
  'developer  511  1  10:00:00  35.0  100000 /usr/local/bin/node /project/vite --host' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 511'* && "$output" == *'elevated CPU'* ]] || fail_test 'allowlisted old high-CPU process missing'
[[ "$output" != *'old high-CPU process'* ]] || fail_test 'allowlisted old high-CPU process was reclassified as generic'

# Browser-helper exclusions must not hide unrelated processes that merely use
# browser-like options (--type=, crashpad) outside a browser app bundle.
printf '%s\n' \
  'developer  512  1  10:00:00  90.0  100000 /opt/tools/worker --type=batch' \
  'developer  513  1  10:00:00  90.0  100000 /opt/tools/crashpad-collector --serve' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'pid 512'* && "$output" == *'old high-CPU process'* ]] || fail_test 'unrelated --type= process was hidden by browser exclusion'
[[ "$output" == *'pid 513'* && "$output" == *'old high-CPU process'* ]] || fail_test 'unrelated crashpad process was hidden by browser exclusion'

printf '%s\n' \
  'developer  501  1  10:00:00  6.0  100000 /opt/opencode opencode --a' \
  'developer  502  1  10:00:00 40.0  100000 /opt/opencode opencode --b' \
  'developer  503  1  10:00:00 12.0  100000 /opt/opencode opencode --c' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
pos_hi="${output%%pid 502*}"; pos_mid="${output%%pid 503*}"; pos_lo="${output%%pid 501*}"
((${#pos_hi} < ${#pos_mid} && ${#pos_mid} < ${#pos_lo})) || fail_test 'review rows were not sorted by CPU descending'

printf '%s\n' \
  'developer  520  1  10:00:00  8.0  100000 /opt/opencode opencode --serve' \
  'developer  521  1  01:00  0.0  100000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --remote-debugging-port=9222' >"$FAKE_PS_OUTPUT"
output="$(run_scan --stop-safe)"
[[ "$output" == *'pid 520'* && "$output" == *'pid 521'* ]] || fail_test 'review rows missing in stop-safe scan'
[[ "$output" != *'Stopped'* ]] || fail_test 'review candidate was stopped'

printf '%s\n' \
  'PID STATUS   INFO' \
  '9001 IDLE     8.5' \
  '9002 IDLE     8.5' >"$FAKE_GRADLE_STATUS"
printf '%s\n' \
  'developer  9001  1  10:00:00  0.0  200000 /usr/bin/java org.gradle.launcher.daemon.bootstrap.GradleDaemon' \
  'developer  9002  1  10:00:00  0.0  200000 /usr/bin/java org.gradle.launcher.daemon.bootstrap.GradleDaemon' >"$FAKE_PS_OUTPUT"
: >"$FAKE_GRADLE_CALLS"; : >"$FAKE_CONTAINERS"
printf '%s\n' '{"status":"Stopped","runtime":"docker"}' >"$FAKE_COLIMA_STATUS"
output="$(run_scan)"
[[ "$output" == *'Gradle'* && "$output" == *'2 idle daemon'* ]] || fail_test 'idle Gradle was not safe'
[[ "$output" != *'pid 9001'* && "$output" != *'pid 9002'* ]] || fail_test 'idle Gradle PIDs still listed under review'
output="$(run_scan --stop-safe)"
[[ "$output" == *'Stopped Gradle daemons'* && -s "$FAKE_GRADLE_CALLS" ]] || fail_test 'gradle --stop was not used'
[[ "$(wc -l <"$FAKE_GRADLE_CALLS" | tr -d ' ')" == 1 ]] || fail_test 'gradle --stop did not run exactly once'

printf '%s\n' \
  'PID STATUS   INFO' \
  '9001 IDLE     8.5' \
  '9003 BUSY     8.5' >"$FAKE_GRADLE_STATUS"
printf '%s\n' \
  'developer  9001  1  10:00:00  0.0  200000 /usr/bin/java org.gradle.launcher.daemon.bootstrap.GradleDaemon' \
  'developer  9003  1  10:00:00  5.0  200000 /usr/bin/java org.gradle.launcher.daemon.bootstrap.GradleDaemon' >"$FAKE_PS_OUTPUT"
: >"$FAKE_GRADLE_CALLS"
output="$(run_scan)"
[[ "$output" != *'idle daemon'* ]] || fail_test 'busy Gradle was reported safe'
[[ "$output" == *'pid 9003'* ]] || fail_test 'busy Gradle daemon was not reviewed'

printf '%s\n' \
  'PID STATUS   INFO' \
  '9001 IDLE     8.5' \
  '9004 CANCELED 8.5' >"$FAKE_GRADLE_STATUS"
output="$(run_scan)"
[[ "$output" != *'idle daemon'* ]] || fail_test 'unknown Gradle status was reported safe'

printf '%s\n' \
  'WARNING: Deprecated Gradle features were used' \
  'PID STATUS   INFO' \
  '9001 IDLE     8.5' >"$FAKE_GRADLE_STATUS"
output="$(run_scan)"
[[ "$output" != *'idle daemon'* ]] || fail_test 'Gradle status with warning banner was reported safe'

printf '%s\n' 'No Gradle daemons are running.' >"$FAKE_GRADLE_STATUS"
printf '%s\n' \
  'PID Uptime Status' \
  '9100 00:10:00 Idle' \
  '9101 2h Idle' >"$FAKE_MVND_STATUS"
printf '%s\n' \
  'developer  9100  1  10:00:00  0.0  200000 /opt/homebrew/bin/mvnd' \
  'developer  9101  1  10:00:00  0.0  200000 /opt/homebrew/bin/mvnd' >"$FAKE_PS_OUTPUT"
: >"$FAKE_MVND_CALLS"
output="$(run_scan)"
[[ "$output" == *'mvnd'* && "$output" == *'2 idle daemon'* ]] || fail_test 'idle mvnd (Uptime Status format) was not safe'
[[ "$output" != *'pid 9100'* && "$output" != *'pid 9101'* ]] || fail_test 'idle mvnd PIDs still listed under review'
output="$(run_scan --stop-safe)"
[[ "$output" == *'Stopped mvnd daemons'* && -s "$FAKE_MVND_CALLS" ]] || fail_test 'mvnd --stop was not used'
[[ "$(wc -l <"$FAKE_MVND_CALLS" | tr -d ' ')" == 1 ]] || fail_test 'mvnd --stop did not run exactly once'

printf '%s\n' \
  'PID Uptime Status' \
  '9100 00:10:00 Idle' \
  '9102 00:01:00 Busy' >"$FAKE_MVND_STATUS"
printf '%s\n' \
  'developer  9100  1  10:00:00  0.0  200000 /opt/homebrew/bin/mvnd' \
  'developer  9102  1  10:00:00  5.0  200000 /opt/homebrew/bin/mvnd' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" != *'idle daemon'* ]] || fail_test 'busy mvnd (Uptime Status format) was reported safe'
printf '%s\n' 'No daemons are running.' >"$FAKE_MVND_STATUS"

printf '%s\n' \
  'developer  9200  1  10:00:00  8.0  100000 /Applications/Docker.app/Contents/MacOS/Docker Desktop' \
  'developer  9201  1  10:00:00  8.0  100000 /Applications/OrbStack.app/Contents/MacOS/OrbStack' \
  'developer  9204  1  10:00:00 90.0 100000 /Applications/Docker.app/Contents/MacOS/com.docker.backend' \
  'developer  9202  1  10:00:00 90.0 500000 qemu-system-x86_64 -machine q35' \
  'developer  9205  1  01:00  0.0  100000 /Applications/Docker.app/Contents/MacOS/Docker Desktop' \
  'developer  9206  1  10:00:00 90.0 100000 /Applications/OrbStack.app/Contents/MacOS/com.orbstack.backend' \
  'developer  9207  1  10:00:00 90.0 100000 /System/Library/Frameworks/Virtualization.framework/Versions/A/XPCServices/com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/com.apple.Virtualization.VirtualMachine' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *'Docker Desktop'* && "$output" == *'pid 9200'* ]] || fail_test 'old Docker Desktop was not reviewed'
[[ "$output" == *'OrbStack'* && "$output" == *'pid 9201'* ]] || fail_test 'old OrbStack was not reviewed'
[[ "$output" != *'pid 9204'* ]] || fail_test 'high-CPU Docker backend was listed separately'
[[ "$output" != *'pid 9205'* ]] || fail_test 'young idle Docker Desktop was reviewed'
[[ "$output" != *'pid 9202'* && "$output" != *'qemu'* ]] || fail_test 'raw qemu was listed for review'
[[ "$output" != *'pid 9206'* ]] || fail_test 'high-CPU OrbStack backend was listed separately'
[[ "$output" != *'pid 9207'* ]] || fail_test 'Virtualization.framework host process was reviewed'

printf '%s\n' \
  'developer  9210  1  08:00:00  0.0  102400 /Applications/Docker.app/Contents/MacOS/Docker Desktop' \
  'developer  9211  1  08:00:00  0.0  524287 /Applications/OrbStack.app/Contents/MacOS/OrbStack' \
  'developer  9212  1  08:00:00  0.0  524288 /Applications/Docker.app/Contents/MacOS/Docker Desktop' \
  'developer  9213  1  08:00:00  0.0  524288 /Applications/OrbStack.app/Contents/MacOS/OrbStack' \
  'developer  9214  1  07:59:59  0.0  524288 /Applications/Docker.app/Contents/MacOS/Docker Desktop' \
  'developer  9215  1  01:00:00  20.0  100000 /Applications/OrbStack.app/Contents/MacOS/OrbStack' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
for pid in 9210 9211 9214; do
	[[ "$output" != *"pid $pid"* ]] || fail_test "below-threshold container app pid $pid was reviewed"
done
for pid in 9212 9213 9215; do
	[[ "$output" == *"pid $pid"* ]] || fail_test "container app at resource threshold pid $pid was not reviewed"
done

long_name_out="$(SLOPSTOP_WIDTH=40 run_scan)"
while IFS= read -r line; do
	((${#line} <= 40)) || fail_test "long name overflowed terminal width: ${#line} <$line>"
done <<<"$long_name_out"

printf '%s\n' \
  'developer  9301  1  10:00:00  25.0  100000 /opt/worker-with-a-really-long-name-for-terminal-width-testing --serve' >"$FAKE_PS_OUTPUT"
narrow_long="$(SLOPSTOP_WIDTH=20 run_scan)"
while IFS= read -r line; do
	((${#line} <= 20)) || fail_test "stacked long name overflowed width 20: ${#line} <$line>"
done <<<"$narrow_long"
[[ "$narrow_long" == *'worker-with-a-rea...'* ]] || fail_test 'expected truncated long process name in narrow output'

make_stub colima 'case "$1 $2" in "status --json") cat "$FAKE_COLIMA_STATUS" ;; esac; case "$1" in stop) echo stopped >>"$FAKE_COLIMA_CALLS" ;; esac'
printf '%s\n' '{"status":"Running","runtime":"docker"}' >"$FAKE_COLIMA_STATUS"
printf '%s\n' 'developer  300  1  9-00:00:00  0.0  100000 /opt/opencode opencode --serve' >"$FAKE_PS_OUTPUT"
: >"$FAKE_CONTAINERS"; : >"$FAKE_COLIMA_CALLS"
output="$(printf '\n' | run_scan --stop)"
[[ "$output" == *'Colima'* && ! -s "$FAKE_COLIMA_CALLS" ]] || fail_test 'declined stop changed state'
output="$(printf 'y\n' | run_scan --stop)"
[[ "$output" == *'Stopped Colima'* && -s "$FAKE_COLIMA_CALLS" ]] || fail_test 'confirmed stop failed'
[[ "$(wc -l <"$FAKE_COLIMA_CALLS" | tr -d ' ')" == 1 ]] || fail_test 'confirmed stop did not run exactly once'
: >"$FAKE_COLIMA_CALLS"
output="$(run_scan --stop-safe)"
[[ "$output" == *'Stopped Colima'* && -s "$FAKE_COLIMA_CALLS" ]] || fail_test 'unprompted stop failed'
[[ "$(wc -l <"$FAKE_COLIMA_CALLS" | tr -d ' ')" == 1 ]] || fail_test 'unprompted stop did not run exactly once'

colima_seen="$test_root/colima-status-seen"
rm -f "$colima_seen"
: >"$FAKE_COLIMA_CALLS"
make_stub colima '
case "$1 $2" in
  "status --json")
    if [[ -f "'"$colima_seen"'" ]]; then
      printf "%s\n" "{\"status\":\"Stopped\",\"runtime\":\"docker\"}"
    else
      : >"'"$colima_seen"'"
      cat "$FAKE_COLIMA_STATUS"
    fi
    ;;
esac
case "$1" in stop) echo stopped >>"$FAKE_COLIMA_CALLS" ;; esac
'
output="$(run_scan --stop-safe)"
[[ "$output" == *'Skipped Colima: state changed'* ]] || fail_test 'changed Colima state was not skipped'
[[ ! -s "$FAKE_COLIMA_CALLS" ]] || fail_test 'changed Colima state still stopped'
make_stub colima 'case "$1 $2" in "status --json") cat "$FAKE_COLIMA_STATUS" ;; esac; case "$1" in stop) echo stopped >>"$FAKE_COLIMA_CALLS" ;; esac'
printf '%s\n' '{"status":"Running","runtime":"docker"}' >"$FAKE_COLIMA_STATUS"
: >"$FAKE_CONTAINERS"

make_stub colima 'case "$1 $2" in "status --json") cat "$FAKE_COLIMA_STATUS" ;; esac; case "$1" in stop) exit 1 ;; esac'
set +e
output="$(run_scan --stop-safe 2>&1)"; exit_status=$?
set -e
[[ "$exit_status" -ne 0 && "$output" == *'Failed to stop Colima'* ]] || fail_test 'Colima stop failure was not reported'
make_stub colima 'case "$1 $2" in "status --json") cat "$FAKE_COLIMA_STATUS" ;; esac; case "$1" in stop) echo stopped >>"$FAKE_COLIMA_CALLS" ;; esac'

set +e
output="$(run_scan --bogus 2>&1)"; exit_status=$?
set -e
[[ "$exit_status" -ne 0 && "$output" == *'Usage:'* ]] || fail_test 'unknown argument accepted'
help_output="$(run_scan --help)"
[[ "$help_output" == *'Usage: slopstop'* ]] || fail_test 'help failed'
[[ "$help_output" == *'--stop'* && "$help_output" == *'--stop-safe'* ]] || fail_test 'help missing stop modes'
[[ "$help_output" == *'Select review candidates with --filter or by PID; --stop asks for confirmation.'* && "$help_output" != *'--pids'* ]] || fail_test 'help missing review selection guidance or includes the removed option'
scan_with_safe="$(run_scan)"
[[ "$scan_with_safe" == *'Colima'* ]] || fail_test 'expected a safe Colima row for footer check'
[[ "$scan_with_safe" != *'Run `slopstop --stop`'* ]] || fail_test 'scan still prints long stop how-to footer'

progress_shown="$test_root/progress-shown"
progress_cleared="$test_root/progress-cleared"
post_clear_log="$test_root/post-clear-commands"
: >"$post_clear_log"
rm -f "$progress_shown" "$progress_cleared"
make_stub id 'if [[ -f "'"$progress_cleared"'" ]]; then echo id >>"'"$post_clear_log"'"; fi; echo developer'
make_stub ps 'if [[ -f "'"$progress_cleared"'" ]]; then echo ps >>"'"$post_clear_log"'"; fi
'"$ps_stub"
make_stub sort 'if [[ -f "'"$progress_cleared"'" ]]; then echo sort >>"'"$post_clear_log"'"; fi; /usr/bin/sort "$@"'
printf '%s\n' \
  "developer  200  1  10:00:00  8.2  420000 /opt/opencode opencode --serve" \
  'developer  202  1  2-00:00:00 1.0 3000000 /usr/bin/java org.gradle.launcher.daemon.bootstrap.GradleDaemon' >"$FAKE_PS_OUTPUT"
make_stub colima 'case "$1 $2" in "status --json") cat "$FAKE_COLIMA_STATUS" ;; esac'
: >"$FAKE_CONTAINERS"
output="$(
	SLOPSTOP_PROGRESS_SHOWN_FILE="$progress_shown" \
	SLOPSTOP_PROGRESS_CLEARED_FILE="$progress_cleared" \
	run_scan
)"
[[ -f "$progress_shown" ]] || fail_test 'progress shown marker was not written'
[[ -f "$progress_cleared" ]] || fail_test 'progress cleared marker was not written'
[[ ! -s "$post_clear_log" ]] || fail_test "expensive command ran after progress clear: $(tr '\n' ' ' <"$post_clear_log")"
[[ "$output" != *'Preparing report'* && "$output" != *'Sampling CPU'* ]] || fail_test 'progress text leaked into non-TTY output'
[[ "$output" == *'Needs review'* && "$output" == *'pid 200'* && "$output" == *'opencode'* ]] || fail_test 'review report missing after progress lifecycle'

printf '%s\n' \
  'developer 710 700 10:00:00 4.0 200000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless' \
  'developer 711 700 10:00:00 3.0 200000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless' \
  'developer 712 1  10:00:00 2.0 200000 chrome-devtools-mcp' \
  'developer 713 1  10:00:00 1.0 200000 /opt/bin/codex' \
  'developer 714 1  10:00:00 0.0 200000 /usr/bin/java org.gradle.launcher.daemon.bootstrap.GradleDaemon' \
  'developer 715 1  00:10    0.0 200000 /opt/bin/codex' >"$FAKE_PS_OUTPUT"
printf '%s\n' 'PID STATUS INFO' '714 IDLE 8.5' >"$FAKE_GRADLE_STATUS"
printf '%s\n' 'PID Status Label' '700 0 xyz.pvrlabs.browser.test' >"$FAKE_LAUNCHCTL_LIST"
output="$(run_scan --filter Chrome)"
[[ "$output" == *'pid 710'* && "$output" == *'pid 711'* && "$output" != *'pid 712'* && "$output" != *'pid 713'* ]] || fail_test 'exact name filter selected incorrect review rows'
[[ "$output" == *"Stop: slopstop --filter 'Chrome' --stop" ]] || fail_test 'footer did not preserve the exact-name filter'
output="$(run_scan --filter 'Chrome*')"
[[ "$output" == *'pid 710'* && "$output" == *'pid 712'* && "$output" != *'Colima'* ]] || fail_test 'wildcard did not filter both sections'
expected_footer="$(printf "\n\nStop: slopstop --filter 'Chrome*' --stop\n")"
[[ "$output" == *"$expected_footer" && "${output%"$expected_footer"}" != *$'\n' ]] || fail_test 'contextual footer or spacing incorrect'
output="$(run_scan --filter "Chrome[!']*")"
[[ "$output" == *"Stop: slopstop --filter 'Chrome[!'\\'']*' --stop" ]] || fail_test 'footer did not shell-quote the explicit filter'
output="$(run_scan)"
[[ "$output" == *"$expected_footer" ]] || fail_test 'unfiltered report did not suggest a relevant stop pattern'
output="$(SLOPSTOP_WIDTH=20 run_scan --filter Chrome)"
[[ "$output" == *$'\n\nSee slopstop --help' ]] || fail_test 'narrow report did not fall back to a help hint'
while IFS= read -r line; do
	((${#line} <= 20)) || fail_test "filtered report overflowed width 20: <$line>"
done <<<"$output"
output="$(run_scan --filter codex)"
[[ "$output" == *'pid 713'* && "$output" != *'pid 715'* && "$output" == *"Stop: slopstop --filter 'codex' --stop" && "$output" != *Chrome* ]] || fail_test 'non-Chrome footer or eligibility incorrect'
output="$(run_scan --filter chrome)"
[[ "$output" == *$'Needs review\n(none)' && "$output" != *'Stop:'* ]] || fail_test 'filter matched despite wrong case or printed an empty footer'
output="$(run_scan --filter Gradle)"
[[ "$output" == *'idle daemon'* && "$output" != *'pid 714'* && "$output" != *'Stop:'* ]] || fail_test 'safe-only filter showed an excluded PID or footer'
[[ "$output" == *"Use: slopstop --filter 'Gradle' --stop-safe"* && "$output" != *'use --stop-safe'* ]] || fail_test 'safe-stop hint omitted the active filter'
output="$(SLOPSTOP_WIDTH=30 run_scan --filter 'Grad*')"
[[ "$output" == *$'Safe to stop\nSee slopstop --help'* && "$output" != *'--stop-safe'* ]] || fail_test 'narrow safe-stop hint suggested an unfiltered or truncated command'
if run_scan --filter >/dev/null 2>&1 || run_scan --filter --stop >/dev/null 2>&1; then fail_test 'missing filter pattern accepted'; fi
if run_scan --pids >/dev/null 2>&1; then fail_test 'removed --pids option accepted'; fi
for first_stop_option in --stop --stop-safe; do
	other_stop_option=--stop
	[[ "$first_stop_option" != --stop ]] || other_stop_option=--stop-safe
	if output="$(run_scan --filter Chrome "$first_stop_option" "$other_stop_option" 2>&1)"; then
		fail_test 'conflicting stop options accepted'
	fi
	[[ "$output" == *'--stop and --stop-safe cannot be combined'* ]] || fail_test 'conflicting stop options did not explain the error'
done

export FAKE_STOP_CALLS="$test_root/stop-calls"
printf '%s\n' 'kill() { printf "kill %s %s\n" "$1" "$2" >>"$FAKE_STOP_CALLS"; [[ "$2" != "${FAKE_KILL_FAILURE:-}" ]]; }' >"$test_root/mock-kill"
make_stub launchctl '
case "$1" in
  list)
    if [[ -n "${FAKE_LAUNCHCTL_RECHECK:-}" && -e "$FAKE_LAUNCHCTL_RECHECK.marker" ]]; then
      cat "$FAKE_LAUNCHCTL_RECHECK"
    else
      [[ -z "${FAKE_LAUNCHCTL_RECHECK:-}" ]] || : >"$FAKE_LAUNCHCTL_RECHECK.marker"
      cat "$FAKE_LAUNCHCTL_LIST"
    fi
    ;;
  remove) printf "remove %s\n" "$2" >>"$FAKE_STOP_CALLS"; [[ -z "${FAKE_REMOVE_FAILURE:-}" ]] ;;
esac'
for args in '--stop abc' '--stop 0' '--stop -1' '--stop 1.2'; do
	if output="$(run_scan $args 2>&1)"; then fail_test "invalid PID accepted: $args"; fi
	[[ "$output" == *'--stop PID must be a positive integer'* ]] || fail_test "invalid PID error missing: $args"
done
for args in '--stop 712 --filter Chrome' '--filter Chrome --stop 712'; do
	if output="$(run_scan $args 2>&1)"; then fail_test "PID and filter accepted: $args"; fi
	[[ "$output" == *'--stop PID cannot be combined with --filter'* ]] || fail_test 'PID and filter error missing'
done
for args in '--stop 712 --stop-safe' '--stop-safe --stop 712'; do
	if output="$(run_scan $args 2>&1)"; then fail_test "conflicting PID stop modes accepted: $args"; fi
	[[ "$output" == *'--stop and --stop-safe cannot be combined'* ]] || fail_test 'conflicting PID stop error missing'
done
if run_scan --pid 712 --stop >/dev/null 2>&1; then fail_test 'removed --pid option accepted'; fi
printf '%s\n' \
  'developer 801 1 10:00:00 0.0 2000000 /usr/bin/java org.gradle.launcher.daemon.bootstrap.GradleDaemon' \
  'developer 802 1 10:00:00 0.0 2000000 /usr/bin/java org.mvndaemon.mvnd.daemon.Server' >"$test_root/daemon-ps"
printf '%s\n' 'PID STATUS INFO' '801 IDLE 8.5' >"$test_root/daemon-gradle-status"
printf '%s\n' 'PID Uptime Status' '802 2h Idle' >"$test_root/daemon-mvnd-status"
printf '%s\n' 'No daemons are running.' >"$test_root/daemon-empty-status"
: >"$FAKE_STOP_CALLS"; : >"$FAKE_GRADLE_CALLS"; : >"$FAKE_MVND_CALLS"
for daemon_pid in 801 802; do
	output="$(FAKE_PS_OUTPUT="$test_root/daemon-ps" FAKE_GRADLE_STATUS="$test_root/daemon-empty-status" FAKE_MVND_STATUS="$test_root/daemon-empty-status" BASH_ENV="$test_root/mock-kill" run_scan --stop "$daemon_pid" <<<n 2>&1)" || fail_test 'eligible daemon control failed'
	[[ "$output" == *"pid $daemon_pid"* ]] || fail_test 'daemon fixture was not eligible without an exclusion'
	output="$(FAKE_PS_OUTPUT="$test_root/daemon-ps" FAKE_GRADLE_STATUS="$test_root/daemon-gradle-status" FAKE_MVND_STATUS="$test_root/daemon-mvnd-status" BASH_ENV="$test_root/mock-kill" run_scan --stop "$daemon_pid" <<<y 2>&1)" || fail_test 'excluded daemon PID scan failed'
	[[ "$output" == *$'Needs review\n(none)'* && "$output" != *'candidates?'* && ! -s "$FAKE_STOP_CALLS" && ! -s "$FAKE_GRADLE_CALLS" && ! -s "$FAKE_MVND_CALLS" ]] || fail_test 'PID mode selected or stopped an excluded daemon'
done

: >"$FAKE_STOP_CALLS"
output="$(BASH_ENV="$test_root/mock-kill" run_scan --stop 712 <<<n 2>&1)" || fail_test 'declining PID stop failed'
[[ "$output" == *'pid 712'* && "$output" != *'pid 710'* && "$output" == *'Stop Chrome DevTools MCP (pid 712)? [y/N]'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'PID selection or confirmation failed'
output="$(BASH_ENV="$test_root/mock-kill" run_scan --stop 712 <<<y 2>&1)" || fail_test 'confirmed PID stop failed'
[[ "$(cat "$FAKE_STOP_CALLS")" == 'kill -TERM 712' ]] || fail_test 'PID stop selected the wrong process'
: >"$FAKE_STOP_CALLS"
output="$(FAKE_PS_RECHECK_START=12:01:00 BASH_ENV="$test_root/mock-kill" run_scan --stop 712 <<<y 2>&1)" || fail_test 'PID identity check failed'
[[ "$output" == *'pid 712: process identity changed'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'PID stop ignored changed identity'
output="$(BASH_ENV="$test_root/mock-kill" run_scan --stop 999999 <<<y 2>&1)" || fail_test 'missing PID failed'
[[ "$output" == *'(none)'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'missing PID stopped a process'
output="$(BASH_ENV="$test_root/mock-kill" run_scan --stop 715 <<<y 2>&1)" || fail_test 'ineligible PID failed'
[[ "$output" == *$'Needs review\n(none)'* && "$output" != *'? [y/N]'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'ineligible PID stopped a process'
output="$(BASH_ENV="$test_root/mock-kill" run_scan --stop 710 <<<n 2>&1)" || fail_test 'declining PID browser stop failed'
[[ "$output" == *'Stop Chrome (pid 710) and its launchctl job xyz.pvrlabs.browser.test? [y/N]'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'PID browser confirmation omitted the launchctl job or stopped it after declining'
output="$(BASH_ENV="$test_root/mock-kill" run_scan --stop 710 <<<y 2>&1)" || fail_test 'PID browser stop failed'
[[ "$(cat "$FAKE_STOP_CALLS")" == 'remove xyz.pvrlabs.browser.test' && "$output" == *'and its launchctl job xyz.pvrlabs.browser.test?'* ]] || fail_test 'PID browser did not use launchctl removal'
: >"$FAKE_STOP_CALLS"
printf '%s\n' 'PID Status Label' '700 0 xyz.pvrlabs.browser.changed' >"$test_root/pid-launchctl-recheck"
output="$(FAKE_LAUNCHCTL_RECHECK="$test_root/pid-launchctl-recheck" BASH_ENV="$test_root/mock-kill" run_scan --stop 710 <<<y 2>&1)" || fail_test 'PID browser association check failed'
[[ "$output" == *'pid 710: launchctl association changed'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'PID browser ignored changed launchctl association'


: >"$FAKE_STOP_CALLS"
output="$(BASH_ENV="$test_root/mock-kill" run_scan --filter 'Chrome*' --stop <<<n 2>&1)" || fail_test 'declining filtered stop failed'
[[ "$output" == *'pid 712'*'3 selected review candidates, including associated launchctl jobs?'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'declined stop did not show candidates or launchctl impact, or still stopped them'
output="$(BASH_ENV="$test_root/mock-kill" run_scan --filter 'Chrome*' --stop <<<y 2>&1)" || fail_test 'confirmed filtered stop failed'
[[ "$(cat "$FAKE_STOP_CALLS")" == $'remove xyz.pvrlabs.browser.test\nkill -TERM 712' && "$output" != *'Stop: slopstop'* ]] || fail_test 'filtered stop did not deduplicate launchctl removal or send SIGTERM'

: >"$FAKE_STOP_CALLS"
output="$(FAKE_PS_RECHECK_START=12:01:00 BASH_ENV="$test_root/mock-kill" run_scan --filter Chrome --stop <<<y 2>&1)" || fail_test 'changed process stop check failed'
[[ "$output" == *'pid 710: process identity changed'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'changed process start time was ignored'
printf '%s\n' 'PID Status Label' '700 0 xyz.pvrlabs.browser.changed' >"$test_root/launchctl-recheck"
output="$(FAKE_LAUNCHCTL_RECHECK="$test_root/launchctl-recheck" BASH_ENV="$test_root/mock-kill" run_scan --filter Chrome --stop <<<y 2>&1)" || fail_test 'changed launchctl stop check failed'
[[ "$output" == *'pid 710: launchctl association changed'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'changed launchctl association was ignored'
: >"$test_root/launchctl-unavailable.marker"
if output="$(FAKE_LAUNCHCTL_RECHECK="$test_root/launchctl-unavailable" BASH_ENV="$test_root/mock-kill" run_scan --filter Chrome --stop <<<y 2>&1)"; then
	fail_test 'unavailable launchctl association returned success'
fi
[[ "$output" == *'Failed to verify launchctl association for pid 710'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'unavailable launchctl association allowed a stop'
printf '%s\n' 'PID Status Label' '710 0 com.example.direct' '700 0 com.example.wrapper' >"$FAKE_LAUNCHCTL_LIST"
output="$(BASH_ENV="$test_root/mock-kill" run_scan --filter Chrome --stop <<<y 2>&1)" || fail_test 'unrecognized job stop check failed'
[[ "$output" == *'Skipped pid 710: managed by an unrecognized launchctl job'*'Skipped pid 711: managed by an unrecognized launchctl job'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'browser associated with an unrecognized job was stopped'
printf '%s\n' 'PID Status Label' >"$FAKE_LAUNCHCTL_LIST"
output="$(BASH_ENV="$test_root/mock-kill" run_scan --filter Chrome --stop <<<y 2>&1)" || fail_test 'unmanaged browser stop failed'
[[ "$(cat "$FAKE_STOP_CALLS")" == $'kill -TERM 710\nkill -TERM 711' ]] || fail_test 'unmanaged browsers did not receive SIGTERM'
: >"$FAKE_STOP_CALLS"
printf '%s\n' 'PID Status Label' '700 0 xyz.pvrlabs.browser.test' >"$FAKE_LAUNCHCTL_LIST"
if output="$(FAKE_REMOVE_FAILURE=1 FAKE_KILL_FAILURE=712 BASH_ENV="$test_root/mock-kill" run_scan --filter 'Chrome*' --stop <<<y 2>&1)"; then
	fail_test 'individual stop failures returned success'
fi
[[ "$output" == *'Failed to stop xyz.pvrlabs.browser.test'*'Failed to stop pid 712'* ]] || fail_test 'individual stop failures were not reported'
[[ "$(cat "$FAKE_STOP_CALLS")" == $'remove xyz.pvrlabs.browser.test\nkill -TERM 712' ]] || fail_test 'failure caused a duplicate stop or prevented a subsequent stop'

: >"$FAKE_STOP_CALLS"; : >"$FAKE_GRADLE_CALLS"; : >"$FAKE_COLIMA_CALLS"
make_stub colima 'case "$1 $2" in "status --json") cat "$FAKE_COLIMA_STATUS" ;; esac; case "$1" in stop) printf "stopped\n" >>"$FAKE_COLIMA_CALLS" ;; esac'
output="$(BASH_ENV="$test_root/mock-kill" run_scan --filter Gradle --stop-safe 2>&1)" || fail_test 'filtered safe stop failed'
[[ "$output" == *'Stopped Gradle daemons'* && -s "$FAKE_GRADLE_CALLS" && ! -s "$FAKE_COLIMA_CALLS" && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'safe stop acted outside the filter'
output="$(BASH_ENV="$test_root/mock-kill" run_scan --filter 'Chrome*' --stop-safe 2>&1)" || fail_test 'review-only safe stop failed'
[[ ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'safe stop acted on review candidates'
output="$(BASH_ENV="$test_root/mock-kill" run_scan --stop <<<y 2>&1)" || fail_test 'unfiltered stop failed'
[[ "$output" == *'Stop all '*'safe candidates?'* && ! -s "$FAKE_STOP_CALLS" ]] || fail_test 'unfiltered stop acted on review candidates'

: >"$FAKE_STOP_CALLS"
printf '%s\n' \
  'developer 720 1 10:00:00 2.0 200000 chrome-devtools-mcp' \
  'developer 721 720 10:00:00 1.0 200000 chrome-devtools-mcp' >"$FAKE_PS_OUTPUT"
printf '%s\n' 'developer 721 1 10:00:00 1.0 200000 chrome-devtools-mcp' >"$test_root/after-parent"
output="$(FAKE_PS_AFTER_PARENT="$test_root/after-parent" BASH_ENV="$test_root/mock-kill" run_scan --filter 'Chrome DevTools MCP' --stop <<<y 2>&1)" || fail_test 'stop failed after the selected parent exited'
[[ "$(cat "$FAKE_STOP_CALLS")" == $'kill -TERM 720\nkill -TERM 721' ]] || fail_test 'reparented child was not stopped after its parent'

printf '%s\n' 'developer 722 1 10:00:00 25.0 200000 /opt/bin/+worker' >"$FAKE_PS_OUTPUT"
output="$(run_scan)"
[[ "$output" == *"Stop: slopstop --filter '\\+*' --stop" ]] || fail_test 'generated stop pattern for a punctuation-prefixed name was too broad'

bash -n "$runner" || fail_test 'syntax check failed'
python3 "$root/tests/test-slopstop-terminal-labels.py" || fail_test 'Terminal AppleScript tests failed'
printf '%s\n' 'slopstop tests passed'
