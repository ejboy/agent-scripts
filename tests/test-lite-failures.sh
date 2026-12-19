#!/usr/bin/env bash
set -uo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
test_root="$(mktemp -d "${TMPDIR:-/tmp}/lite-failures.XXXXXX")" || exit 1
trap 'rm -rf -- "$test_root"' EXIT
cd "$test_root" || exit 1

fail_test() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

mkdir bin
cat >bin/go <<'SH'
#!/bin/sh
cat input
exit 17
SH
ln -s go bin/npm
cat >bin/awk <<'SH'
#!/bin/sh
if [ "$1" = 'END { print NR }' ]; then
	printf 'count\n' >>counts
fi
exec "$REAL_AWK" "$@"
SH
chmod +x bin/go bin/awk
REAL_AWK="$(command -v awk)"
export REAL_AWK PATH="$PWD/bin:$PATH" GOCACHE="$PWD/cache"

check_failure() {
	local tool="$1" selected="$2" counts_expected="$3" status=0 log
	: >counts
	if [[ "$tool" == go ]]; then
		"$root/scripts/go-lite" test ./... >output || status=$?
		log="$(sed -n 's/^  //p' output)"
	else
		"$root/scripts/npm-lite" run verify >output || status=$?
		log="$(sed -n 's/^Log: //p' output)"
	fi
	[[ "$status" == 17 ]] || fail_test "$tool returned $status"
	cmp input "$log" || fail_test "$tool changed retained bytes"
	[[ "$(<counts)" == "$counts_expected" ]] || fail_test "$tool unexpected line count passes"
	if [[ "$selected" == yes ]]; then
		grep -q '^\[failure diagnostics selected' output || fail_test "$tool missing selection banner"
	else
		[[ "$(<output)" == *$'\n\n'"$(<input)"$'\n'* ]] || fail_test "$tool changed short output"
	fi
}

for tool in go npm; do
	printf 'line %s\n' {1..79} >input
	printf 'line 80' >>input
	check_failure "$tool" no count
	printf '\nline 81' >>input
	check_failure "$tool" yes count
	printf '%07000d' 0 >input
	check_failure "$tool" no count
	printf x >>input
	check_failure "$tool" yes ''
done

printf 'line %s\n' {1..100} >input
check_failure go yes count
{
	head -n 24 input
	printf '%s\n' '[... diagnostics omitted ...]'
	tail -n 24 input
} >expected
sed '1,3d; /^$/,$d' output >excerpt
cmp expected excerpt || fail_test 'incorrect Go head or tail window'

{
	printf 'line %s\n' {1..4}
	printf '\033[31mFAIL\033[0m package\n'
	printf 'line %s\n' {6..40}
	printf '%s\n' 'panic: later marker'
	printf 'line %s\n' {42..100}
} >input
check_failure go yes count
{
	sed -n '3,13p' input
	printf '%s\n' '[... diagnostics omitted ...]'
	tail -n 24 input
} >expected
sed '1,3d; /^$/,$d' output >excerpt
cmp expected excerpt || fail_test 'colored first Go failure context changed'

printf 'line %s\n' {1..94} >input
printf '%s\n' '--- FAIL: TestLate' >>input
printf 'line %s\n' {96..100} >>input
check_failure go yes count
tail -n 24 input >expected
sed '1,3d; /^$/,$d' output >excerpt
cmp expected excerpt || fail_test 'overlapping Go failure context changed'
printf '%s\n' 'lite failure tests passed'
