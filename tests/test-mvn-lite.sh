#!/usr/bin/env bash
set -uo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
test_root="$(mktemp -d "${TMPDIR:-/tmp}/mvn-lite-test.XXXXXX")"
trap 'rm -rf "$test_root"' EXIT

runner="$root/scripts/mvn-lite"
project="$test_root/project with spaces"
bin_dir="$test_root/bin"
no_mvn_bin="$test_root/no-mvn-bin"
override_log_dir="$test_root/override logs"
mkdir -p "$project" "$bin_dir" "$no_mvn_bin"
project="$(cd -- "$project" && pwd)"
cp "$root/tests/fixtures/fake-mvn" "$bin_dir/mvn"
chmod +x "$bin_dir/mvn"

export FAKE_MVN="$bin_dir/mvn"
export FAKE_ARGS_FILE="$test_root/args"
export FAKE_INVOKED_FILE="$test_root/invoked"
export FAKE_PROJECT_DIR="$project"

fail_test() {
	echo "FAIL: $1" >&2
	exit 1
}

assert_file_contains() {
	grep -Fq -- "$2" "$1" || fail_test "expected $1 to contain: $2"
}

assert_output_under_bytes() {
	local output="$1"
	local limit="$2"
	local byte_count
	byte_count="$(printf '%s' "$output" | wc -c)"
	((byte_count < limit)) || fail_test "expected output below $limit bytes, got $byte_count"
}

assert_output_occurrences() {
	local output="$1"
	local text="$2"
	local expected="$3"
	local actual
	actual="$(grep -Fc -- "$text" <<<"$output")"
	[[ "$actual" -eq "$expected" ]] ||
		fail_test "expected $expected occurrences of '$text', got $actual"
}

file_mode() {
	stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"
}

assert_args() {
	local expected_file="$test_root/expected-args"
	printf '%s\n' "$@" >"$expected_file"
	diff -u "$expected_file" "$FAKE_ARGS_FILE" || fail_test "Maven arguments differed"
}

run_from_project() {
	(
		cd "$project"
		PATH="$bin_dir:$PATH" "$runner" "$@"
	)
}

failure_log_from_output() {
	sed -n 's/^  //p' <<<"$1" | grep '/maven-.*\.log\.' | tail -n 1
}

export FAKE_MODE=success
export FAKE_NAME=mvn
cat >"$project/mvnw" <<'EOF'
#!/usr/bin/env bash
FAKE_NAME=wrapper exec "$FAKE_MVN" "$@"
EOF
chmod +x "$project/mvnw"

version_comment="$(sed -n 's/^# mvn-lite //p' "$runner" | head -n 1)"
version_constant="$(sed -n 's/^readonly AGENT_SCRIPTS_VERSION="\([^"]*\)"$/\1/p' "$runner")"
[[ -n "$version_comment" && "$version_comment" == "$version_constant" ]] ||
	fail_test "provenance comment and version constant differ"

rm -f "$FAKE_INVOKED_FILE"
output="$(run_from_project --help-mvn-lite)"
[[ "$output" == "mvn-lite $version_constant"$'\nIntroverted Maven for coding agents\n\n'* ]] ||
	fail_test "wrapper help version heading missing"
[[ "$output" == *'Usage:'* ]] || fail_test "wrapper help usage missing"
[[ "$output" == *'mvn-lite [wrapper options] [Maven arguments]'* ]] ||
	fail_test "wrapper help invocation missing"
[[ "$output" == *'--full, --raw'* ]] || fail_test "wrapper full-output help missing"
[[ "$output" == *'--keep-log'* ]] || fail_test "wrapper keep-log help missing"
[[ "$output" == *'--help-mvn-lite'* ]] || fail_test "wrapper help option missing"
[[ "$output" == *'--help and --version are passed through to Maven.'* ]] ||
	fail_test "Maven passthrough help missing"
[[ ! -e "$FAKE_INVOKED_FILE" ]] || fail_test "wrapper help invoked Maven"

output="$(run_from_project test)"
assert_file_contains "$FAKE_INVOKED_FILE" "wrapper"
assert_args -B -ntp -Dstyle.color=never test
[[ "$output" == "PASS · 1.234 s" ]] || fail_test "unexpected compact success output: $output"
[[ "$(printf '%s\n' "$output" | wc -l)" -eq 1 ]] || fail_test "compact success output was not one line"
if find "$project/.agent-logs" -type f -name 'maven-*.log.*' -print -quit | grep -q .; then
	fail_test "successful compact log was not removed"
fi

export FAKE_MODE=read-stdin
output="$(printf 'terminal input\n' | run_from_project test)"
[[ "$output" == "PASS · 1.234 s" ]] || fail_test "compact Maven inherited stdin: $output"
if command -v script >/dev/null 2>&1; then
	stdin_pid_file="$test_root/stdin-pid"
	stdin_timeout_file="$test_root/stdin-timeout"
	stdin_pty_launcher="$test_root/stdin-pty-launcher"
	cat >"$stdin_pty_launcher" <<'EOF'
#!/usr/bin/env bash
set -uo pipefail
cd "$FAKE_PROJECT_DIR" || exit 1
wrapper_pid="$$"
(
	for _ in {1..40}; do
		kill -0 "$wrapper_pid" 2>/dev/null || exit 0
		sleep 0.05
	done
	printf 'timed out\n' >"$FAKE_STDIN_TIMEOUT_FILE"
	if [[ -f "$FAKE_STDIN_PID_FILE" ]]; then
		read -r child_pid <"$FAKE_STDIN_PID_FILE"
		kill -TERM "$child_pid" 2>/dev/null || true
		kill -CONT "$child_pid" 2>/dev/null || true
	fi
) &
exec "$MVN_LITE_RUNNER" test
EOF
	chmod +x "$stdin_pty_launcher"
	export FAKE_STDIN_PID_FILE="$stdin_pid_file"
	export FAKE_STDIN_TIMEOUT_FILE="$stdin_timeout_file"
	export MVN_LITE_RUNNER="$runner"
	export FAKE_MODE=read-tty
	if script -q /dev/null true </dev/null >/dev/null 2>&1; then
		output="$(cd "$test_root" && script -q /dev/null ./stdin-pty-launcher </dev/null 2>&1)"
	else
		output="$(cd "$test_root" && script -q -c ./stdin-pty-launcher /dev/null </dev/null 2>&1)"
	fi
	[[ "$output" == *"PASS · 1.234 s"* ]] || fail_test "compact Maven did not complete under a PTY: $output"
	[[ ! -f "$stdin_timeout_file" ]] || fail_test "compact Maven stopped while reading /dev/tty"
fi

rm -f "$project/mvnw"
export FAKE_MODE=success
output="$(run_from_project)"
[[ "$output" == "PASS · 1.234 s" ]] || fail_test "no-argument invocation failed: $output"
assert_args -B -ntp -Dstyle.color=never

output="$(run_from_project '-Dname=value with spaces' clean verify)"
assert_file_contains "$FAKE_INVOKED_FILE" "mvn"
assert_args -B -ntp -Dstyle.color=never '-Dname=value with spaces' clean verify

output="$(umask 000; run_from_project --keep-log test)"
log_file="$(sed -n 's/^Full Maven log: //p' <<<"$output")"
[[ -f "$log_file" ]] || fail_test "kept log does not exist"
[[ "$log_file" == "$project/.agent-logs/maven/"* ]] || fail_test "default log is not under caller directory"
mode="$(file_mode "$log_file")"
(( (8#$mode & 077) == 0 )) || fail_test "kept log permissions were $mode, expected private permissions"
rm -f "$log_file"

output="$(MVN_LITE_LOG_DIR="$override_log_dir" run_from_project --keep-log test)"
log_file="$(sed -n 's/^Full Maven log: //p' <<<"$output")"
[[ -f "$log_file" && "$log_file" == "$override_log_dir/"* ]] || fail_test "log override was not used"
rm -f "$log_file"

cat >"$bin_dir/mktemp" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$bin_dir/mktemp"
rm -f "$FAKE_INVOKED_FILE"
set +e
output="$(run_from_project test 2>&1)"
status=$?
set -e
rm -f "$bin_dir/mktemp"
[[ "$status" -eq 2 ]] || fail_test "log-creation failure status was $status"
[[ "$output" == *'Error: could not create Maven log in:'* ]] || fail_test "log-creation failure was unclear"
[[ "$output" != *$'FAIL\n'* ]] || fail_test "log-creation failure was reported as a Maven failure"
[[ ! -e "$FAKE_INVOKED_FILE" ]] || fail_test "Maven ran after log creation failed"

cat >"$bin_dir/rm" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$bin_dir/rm"
set +e
output="$(run_from_project test 2>&1)"
status=$?
set -e
rm -f "$bin_dir/rm"
[[ "$status" -eq 0 ]] || fail_test "log-removal warning changed the successful status"
[[ "$output" == *'PASS · 1.234 s'* ]] || fail_test "log-removal warning omitted successful result"
[[ "$output" == *'Warning: could not remove Maven log:'* ]] || fail_test "log-removal failure was not reported"

output="$(run_from_project -B --batch-mode -ntp --no-transfer-progress -Dstyle.color=auto test)"
assert_args -B --batch-mode -ntp --no-transfer-progress -Dstyle.color=auto test

output="$(run_from_project test --full)"
[[ "$output" == PASS* ]] || fail_test "wrapper option after Maven argument was intercepted"
assert_args -B -ntp -Dstyle.color=never test --full

output="$(run_from_project --full '-Dname=value with spaces' verify)"
[[ "$output" == *'[INFO] BUILD SUCCESS'* && "$output" != PASS* ]] || fail_test "--full did not stream Maven output"
assert_args '-Dname=value with spaces' verify

output="$(run_from_project --raw verify)"
[[ "$output" == *'[INFO] BUILD SUCCESS'* && "$output" != PASS* ]] || fail_test "--raw did not stream Maven output"
assert_args verify

for informational_flag in -h --help -v --version -V --show-version; do
	case "$informational_flag" in
		-h|--help)
			export FAKE_MODE=help
			expected_text='usage: mvn'
			;;
		*)
			export FAKE_MODE=version
			expected_text='Apache Maven 3.9.9'
			;;
	esac
	set +e
	output="$(run_from_project "$informational_flag")"
	status=$?
	set -e
	[[ "$status" -eq 0 ]] || fail_test "$informational_flag status was $status"
	[[ "$output" == *"$expected_text"* && "$output" != PASS* ]] || fail_test "$informational_flag was not passed through"
	assert_args "$informational_flag"
done

export FAKE_MODE=help
output="$(run_from_project -- --help)"
[[ "$output" == *'usage: mvn'* && "$output" != PASS* ]] || fail_test "-- --help was not passed through"
assert_args --help

old_log="$project/.agent-logs/maven/maven-20000101-000000-1.log.old"
recent_log="$project/.agent-logs/maven/maven-recent.log.kept"
unrelated_log="$project/.agent-logs/maven/notes.old"
printf 'old Maven log\n' >"$old_log"
printf 'recent Maven log\n' >"$recent_log"
printf 'unrelated log\n' >"$unrelated_log"
touch -t 200001010000 "$old_log" "$unrelated_log"
export FAKE_MODE=success
output="$(run_from_project test)"
[[ -f "$old_log" ]] || fail_test "success pruned an old Maven log"

export FAKE_MODE=compiler
set +e
output="$(run_from_project test 2>&1)"
status=$?
set -e
[[ "$status" -eq 17 ]] || fail_test "compiler status was $status"
[[ ! -e "$old_log" ]] || fail_test "failure did not prune an old Maven log"
[[ -f "$recent_log" ]] || fail_test "failure pruned a recent Maven log"
[[ -f "$unrelated_log" ]] || fail_test "failure pruned an unrelated file"
[[ "$output" == *'Compiler: src/main/java/App.java:4:9 — cannot find symbol'* ]] || fail_test "compiler summary missing"
[[ "$output" == *'Compiler detail: symbol:   variable missing'* ]] || fail_test "compiler detail missing"
[[ "$output" == *'Goal: org.apache.maven.plugins:maven-compiler-plugin:compile'* ]] || fail_test "compiler goal missing"
log_file="$(failure_log_from_output "$output")"
[[ -f "$log_file" ]] || fail_test "failed compiler log missing"

export FAKE_MODE=surefire-failure
set +e
output="$(run_from_project -Dpassword=secret test 2>&1)"
status=$?
set -e
[[ "$status" -eq 1 ]] || fail_test "Surefire status was $status"
[[ "$output" == *'Test: com.example.AppTest.shouldRejectInvalidInput'* ]] || fail_test "Surefire test summary missing"
[[ "$output" != *'Test: Tests run:'* ]] || fail_test "Surefire suite summary was reported as a test"
[[ "$output" == *'Exception: java.lang.AssertionError: expected 400'* ]] || fail_test "Surefire exception missing"
[[ "$output" == *'surefire-reports'* ]] || fail_test "Surefire report hint missing"
[[ "$output" != *secret* ]] || fail_test "compact failure output exposed command secret"
[[ "$output" != *'Maven command:'* ]] || fail_test "compact failure output printed Maven command"
[[ "$output" == *'Full Maven log:'* ]] || fail_test "failure log path missing"
[[ "$output" == *'Re-run with --full for complete live output.'* ]] || fail_test "full-output guidance missing"
log_file="$(failure_log_from_output "$output")"
[[ -f "$log_file" ]] || fail_test "Surefire failure log missing"

export FAKE_MODE=failsafe-failure
set +e
output="$(run_from_project verify 2>&1)"
status=$?
set -e
[[ "$status" -eq 1 ]] || fail_test "Failsafe status was $status"
[[ "$output" == *'Test: shouldStartService(com.example.AppIT)'* ]] || fail_test "legacy Failsafe test summary missing"
[[ "$output" == *'Exception: java.lang.IllegalStateException: service unavailable'* ]] || fail_test "Failsafe exception missing"
[[ "$output" == *'failsafe-reports'* ]] || fail_test "Failsafe report hint missing"

export FAKE_MODE=dependency-resolution
set +e
output="$(run_from_project package 2>&1)"
status=$?
set -e
[[ "$status" -eq 1 ]] || fail_test "dependency status was $status"
[[ "$output" == *'Dependency: Failed to execute goal on project app: Could not resolve dependencies for project'* ]] || fail_test "dependency resolution summary missing"
[[ "$output" == *'Dependency: Could not find artifact com.example:missing-lib'* ]] || fail_test "missing artifact summary missing"
[[ "$output" != *'Goal: on project app: Could not resolve dependencies'* ]] ||
	fail_test "dependency failure was duplicated as a plugin goal"

export FAKE_MODE=large-reactor
status=0
output="$(run_from_project verify 2>&1)" || status=$?
[[ "$status" -eq 1 && "$output" == *"Failed module: $(printf '%050d' 1)"$'\n'* ]] || fail_test "single-dot module missing or padded"
[[ "$output" == *'Failed module: Very long integration service for the billing platform 2.1'* ]] || fail_test "unpadded module missing"
assert_output_occurrences "$output" 'Failed module:' 12
[[ "$output" == *'15 more failed modules omitted'* ]] || fail_test "omitted module count missing"
assert_output_occurrences "$output" 'Test: Example.test' 6
[[ "$output" == *'Dependency: Could not find artifact lib1'* && "$output" == *'Maven: Non-resolvable parent POM'* ]] ||
	fail_test "large reactor displaced dependency or POM errors"
[[ "$(sed -n '/^Failure summary:$/,/^$/p' <<<"$output" | grep -c '^  ')" -eq 24 ]] || fail_test "large reactor summary budget changed"

export FAKE_MODE=crowded
status=0
output="$(run_from_project verify 2>&1)" || status=$?
[[ "$status" -eq 1 && "$output" == *'Compiler: App.java:4:9'*'Test: Example.broken'*'Exception: java.lang.AssertionError'* ]] ||
	fail_test "generic goals displaced compiler or test diagnostics"
[[ "$(grep -Ec '^  (Goal|Cause|Compiler|Test|Exception):' <<<"$output")" -eq 24 ]] || fail_test "crowded summary exceeded or underfilled its budget"

export FAKE_MODE=nested-project
status=0
output="$(run_from_project verify 2>&1)" || status=$?
[[ "$status" -eq 1 && "$output" == *'Goal: demo:check on project api'*'Cause: Failed to execute goal demo:build on project web: missing input (project api)'* ]] ||
	fail_test "nested project reference displaced the outer cause"

export FAKE_MODE=reactor-only
status=0
output="$(run_from_project verify 2>&1)" || status=$?
[[ "$status" -eq 1 && "$output" == *'Failed module: Web'*'Maven log tail:'*'Custom diagnostic'* ]] ||
	fail_test "reactor summary hid the fallback diagnostic"

export FAKE_MODE=reactor
status=0
output="$(run_from_project verify 2>&1)" || status=$?
[[ "$status" -eq 1 ]] || fail_test "reactor status was $status"
[[ "$output" == *'Failed module: API Server'*'Failed module: Web'* ]] || fail_test "failed reactor modules missing"
[[ "$output" != *'Failed module: Core'* && "$output" != *'Failed module: Docs'* ]] || fail_test "non-failing module reported"
for module in api web; do
	assert_output_occurrences "$output" "Goal: demo:check on project $module" 1
	assert_output_occurrences "$output" "Cause: validation failed (project $module)" 1
done

export FAKE_MODE=goal
set +e
output="$(run_from_project test 2>&1)"
status=$?
set -e
[[ "$status" -eq 9 ]] || fail_test "goal status was $status"
[[ "$output" == *'Goal: org.apache.maven.plugins:maven-enforcer-plugin:enforce'* ]] || fail_test "plugin goal missing"
[[ "$output" != *'Cause:'* ]] || fail_test "goal-only failure invented a cause"
[[ "$output" != *'surefire-reports'* ]] || fail_test "non-test failure showed test hints"
[[ "$output" == *'Full Maven log:'* ]] || fail_test "goal-only failure log path missing"

export FAKE_MODE=goal-cause
set +e
output="$(run_from_project test 2>&1)"
status=$?
set -e
[[ "$status" -eq 11 ]] || fail_test "goal-cause status was $status"
[[ "$output" == *'Goal: org.apache.maven.plugins:maven-surefire-plugin:3.2.5:test (default-test)'* ]] ||
	fail_test "goal-cause plugin goal missing"
[[ "$output" == *'Cause: Unable to create temporary directory'* ]] ||
	fail_test "immediate plugin cause missing"
assert_output_occurrences "$output" 'Cause: Unable to create temporary directory' 1
[[ "$output" != *'Execution default-test failed:'* ]] || fail_test "execution scaffolding remained in cause"
[[ "$output" != *'MojoExecutionException'* ]] || fail_test "MojoExecutionException remained in cause"
[[ "$output" != *'Help 1'* ]] || fail_test "Help reference remained in cause output"
[[ "$output" == *'Full Maven log:'* ]] || fail_test "goal-cause failure log path missing"
assert_output_under_bytes "$output" 1000
log_file="$(failure_log_from_output "$output")"
[[ -f "$log_file" ]] || fail_test "goal-cause failure log missing"
assert_file_contains "$log_file" 'Execution default-test failed: Unable to create temporary directory -> [Help 1]'

export FAKE_MODE=goal-mojo-cause
set +e
output="$(run_from_project test 2>&1)"
status=$?
set -e
[[ "$status" -eq 12 ]] || fail_test "MojoExecutionException cause status was $status"
[[ "$output" == *'Cause: Generated output directory is not writable'* ]] ||
	fail_test "MojoExecutionException cause missing"
[[ "$output" != *'MojoExecutionException'* ]] || fail_test "MojoExecutionException scaffolding remained"

export FAKE_MODE=goal-raw-cause
set +e
output="$(run_from_project test 2>&1)"
status=$?
set -e
[[ "$status" -eq 13 ]] || fail_test "raw goal cause status was $status"
[[ "$output" == *'Cause: Generated output directory is not writable'* ]] ||
	fail_test "raw immediate plugin cause missing"
[[ "$output" != *'Help 1'* ]] || fail_test "Help reference remained in raw cause output"

export FAKE_MODE=maven-command-error
set +e
output="$(run_from_project teest 2>&1)"
status=$?
set -e
[[ "$status" -eq 2 ]] || fail_test "Maven command error status was $status"
[[ "$output" == *'Maven: Unknown lifecycle phase "teest"'* ]] || fail_test "Maven command error summary missing"
[[ "$output" != *'Available lifecycle phases'* ]] || fail_test "lifecycle listing remained in compact output"
[[ "$output" != *'You must specify a valid lifecycle phase'* ]] || fail_test "lifecycle guidance remained in compact output"
[[ "$output" != *'Help 1'* ]] || fail_test "lifecycle Help reference remained in compact output"
[[ "$output" == *'Full Maven log:'* ]] || fail_test "Maven command failure log path missing"
assert_output_under_bytes "$output" 1000
log_file="$(failure_log_from_output "$output")"
[[ -f "$log_file" ]] || fail_test "Maven command failure log missing"
assert_file_contains "$log_file" 'Available lifecycle phases are:'

export FAKE_MODE=maven-no-plugin
set +e
output="$(run_from_project validate 2>&1)"
status=$?
set -e
[[ "$status" -eq 2 ]] || fail_test "missing-plugin status was $status"
[[ "$output" == *"Maven: No plugin found for prefix 'missing' in the current project and in the plugin groups [org.apache.maven.plugins, org.codehaus.mojo]"* ]] ||
	fail_test "missing-plugin subject or groups missing"
[[ "$output" != *'available from the repositories'* ]] || fail_test "repository listing remained in missing-plugin output"
[[ "$output" != *'Help 1'* ]] || fail_test "missing-plugin Help reference remained"
assert_output_under_bytes "$output" 1000

export FAKE_MODE=maven-parent-pom
set +e
output="$(run_from_project validate 2>&1)"
status=$?
set -e
[[ "$status" -eq 2 ]] || fail_test "parent-POM status was $status"
[[ "$output" == *'Maven: Non-resolvable parent POM for com.example:app:1.0:'* ]] ||
	fail_test "parent-POM coordinates missing"
[[ "$output" == *'Could not find artifact com.example:parent:pom:1.0 in central'* ]] ||
	fail_test "parent-POM resolution reason missing"
[[ "$output" != *'@ /workspace/pom.xml'* ]] || fail_test "parent-POM location suffix remained"
[[ "$output" != *'Help 2'* ]] || fail_test "parent-POM Help reference remained"
assert_output_under_bytes "$output" 1000

export FAKE_MODE=maven-requires-project
set +e
output="$(run_from_project validate 2>&1)"
status=$?
set -e
[[ "$status" -eq 2 ]] || fail_test "requires-project status was $status"
[[ "$output" == *'Maven: The goal you specified requires a project to execute but there is no POM in this directory (/workspace)'* ]] ||
	fail_test "requires-project sentence missing"
[[ "$output" != *'Please verify'* ]] || fail_test "requires-project continuation remained"
[[ "$output" != *'Help 1'* ]] || fail_test "requires-project Help reference remained"
assert_output_under_bytes "$output" 1000

export FAKE_MODE=maven-pom-problems
set +e
output="$(run_from_project validate 2>&1)"
status=$?
set -e
[[ "$status" -eq 2 ]] || fail_test "POM-problems status was $status"
[[ "$output" == *'Maven: Some problems were encountered while processing the POMs:'* ]] ||
	fail_test "POM-problems heading missing"
[[ "$output" == *"Maven: 'dependencies.dependency.version' for com.example:library:jar is missing."* ]] ||
	fail_test "first concrete POM problem missing"
[[ "$output" != *'build.plugins.plugin.version'* ]] || fail_test "more than one concrete POM problem was included"
[[ "$output" != *'@ /workspace/pom.xml'* ]] || fail_test "POM-problem location suffix remained"
[[ "$output" != *'Help 2'* ]] || fail_test "POM-problem Help reference remained"
assert_output_under_bytes "$output" 1000

export FAKE_MODE=unknown
set +e
output="$(run_from_project test 2>&1)"
status=$?
set -e
[[ "$status" -eq 7 ]] || fail_test "unknown status was $status"
[[ "$output" == *'Maven log tail:'* ]] || fail_test "unknown failure did not use log tail"
tail_lines="$(awk '
	/^Maven log tail:$/ { capture = 1; next }
	capture && /^$/ { exit }
	capture { count++ }
	END { print count + 0 }
' <<<"$output")"
((tail_lines <= 80)) || fail_test "unknown fallback printed $tail_lines log lines"
[[ "$tail_lines" -eq 80 ]] || fail_test "unknown fallback expected 80 lines, got $tail_lines"

cat >"$project/mvnw" <<'EOF'
#!/usr/bin/env bash
exec "$FAKE_MVN" "$@"
EOF
chmod +x "$project/mvnw"
signal_pid_file="$test_root/signal-pid"
signal_exit_file="$test_root/signal-exit"
signal_timeout_file="$test_root/signal-timeout"
signal_launcher="$test_root/signal-launcher"
cat >"$signal_launcher" <<'EOF'
#!/usr/bin/env bash
set -u
runner="$1"
pid_file="$2"
signal="$3"
timeout_file="$4"
(
	for _ in {1..50}; do
		[[ -f "$pid_file" ]] && break
		sleep 0.05
	done
	kill "-$signal" "$$"
	for _ in {1..20}; do
		kill -0 "$$" 2>/dev/null || exit 0
		sleep 0.05
	done
	printf '%s\n' "$signal" >"$timeout_file"
	kill -TERM "$$" 2>/dev/null || true
) &
exec "$runner" test
EOF
chmod +x "$signal_launcher"
for signal_case in INT:130 TERM:143; do
	signal="${signal_case%%:*}"
	expected_status="${signal_case##*:}"
	rm -f "$signal_pid_file" "$signal_exit_file" "$signal_timeout_file"
	set +e
	output="$(
		cd "$project" &&
		FAKE_MODE=wait-for-signal \
		FAKE_SIGNAL_PID_FILE="$signal_pid_file" \
		FAKE_SIGNAL_EXIT_FILE="$signal_exit_file" \
		PATH="$bin_dir:$PATH" \
		"$(command -v bash)" "$signal_launcher" "$runner" "$signal_pid_file" "$signal" "$signal_timeout_file" 2>&1
	)"
	status=$?
	set -e
	[[ "$status" -eq "$expected_status" ]] || fail_test "SIG$signal status was $status"
	[[ -f "$signal_pid_file" ]] || fail_test "SIG$signal fixture did not start"
	[[ -f "$signal_exit_file" ]] || fail_test "Maven child did not complete SIG$signal cleanup"
	[[ ! -f "$signal_timeout_file" ]] || fail_test "SIG$signal did not stop mvn-lite promptly"
done
rm -f "$project/mvnw"

mv "$bin_dir/mvn" "$bin_dir/mvn.saved"
ln -s "$(command -v dirname)" "$no_mvn_bin/dirname"
ln -s "$(command -v date)" "$no_mvn_bin/date"
bash_bin="$(command -v bash)"
set +e
output="$(cd "$project" && PATH="$no_mvn_bin" "$bash_bin" "$runner" test 2>&1)"
status=$?
set -e
[[ "$status" -eq 2 ]] || fail_test "missing Maven status was $status"
[[ "$output" == *'neither an executable ./mvnw nor mvn on PATH was found'* ]] || fail_test "missing Maven error unclear"

echo "mvn-lite tests passed"
