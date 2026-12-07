#!/usr/bin/env bats
# Runs the script under $SH (default: sh). CI runs it under dash and bash.
# Network-free: all URLs are file:// fixtures.

setup() {
	T=$(mktemp -d)
	SCRIPT="$BATS_TEST_DIRNAME/../bin/cf-ips-sync"
	FIX="$BATS_TEST_DIRNAME/fixtures"
	OUT="$T/out/cloudflare.lst"
	mkdir -p "$T/out"
	SH=${SH:-sh}
}

teardown() { rm -rf "$T"; }

# conf [extra KEY=VALUE lines...]
conf() {
	{
		echo "OUTPUT_FILE='$OUT'"
		echo "SOURCE=api"
		echo "API_URL='file://$FIX/api-ok.json'"
		echo "LOCK_FILE='$T/lock'"
		echo "CURL_OPTS='--max-time 5'"
		echo "CHECK_CMD='true'"
		echo "RELOAD_CMD='touch $T/reloaded'"
		for l in "$@"; do echo "$l"; done
	} >"$T/conf"
	chmod 600 "$T/conf"
}

run_sync() { run "$SH" "$SCRIPT" -c "$T/conf" "$@"; }

entries() { grep -cv '^#' "$1"; }

seed_old_list() { # n entries
	echo "# old" >"$OUT"
	i=0
	while [ "$i" -lt "$1" ]; do echo "10.$i.0.0/16" >>"$OUT"; i=$((i + 1)); done
}

@test "first run writes 15 v4 + 7 v6 with header and reloads" {
	conf
	run_sync
	[ "$status" -eq 0 ]
	[ "$(entries "$OUT")" -eq 22 ]
	head -1 "$OUT" | grep -q '^# Cloudflare IP ranges'
	grep -qx '173.245.48.0/20' "$OUT"
	grep -qx '2c0f:f248::/32' "$OUT"
	[ -f "$T/reloaded" ]
}

@test "second run with same data: unchanged, no reload" {
	conf
	run_sync
	rm -f "$T/reloaded"
	run_sync
	[ "$status" -eq 0 ]
	[[ "$output" == *unchanged* ]]
	[ ! -f "$T/reloaded" ]
}

@test "text source works and strips CRLF" {
	conf "SOURCE=text" "V4_URL='file://$FIX/ips-v4.txt'" "V6_URL='file://$FIX/ips-v6.txt'"
	run_sync
	[ "$status" -eq 0 ]
	[ "$(entries "$OUT")" -eq 22 ]
	! grep -q $'\r' "$OUT"
}

@test "api and text sources produce identical files" {
	conf
	run_sync
	cp "$OUT" "$T/api.lst"
	conf "SOURCE=text" "V4_URL='file://$FIX/ips-v4.txt'" "V6_URL='file://$FIX/ips-v6.txt'"
	run_sync
	cmp "$OUT" "$T/api.lst"
}

@test "download failure: exit 2, existing file untouched" {
	seed_old_list 20
	cp "$OUT" "$T/before"
	conf "API_URL='file://$FIX/does-not-exist.json'"
	run_sync
	[ "$status" -eq 2 ]
	cmp "$OUT" "$T/before"
	[ ! -f "$T/reloaded" ]
}

@test "empty text list: exit 2, nothing written" {
	conf "SOURCE=text" "V4_URL='file://$FIX/empty.txt'" "V6_URL='file://$FIX/ips-v6.txt'"
	run_sync
	[ "$status" -eq 2 ]
	[ ! -f "$OUT" ]
}

@test "API success:false: exit 2" {
	conf "API_URL='file://$FIX/api-fail.json'"
	run_sync
	[ "$status" -eq 2 ]
	[ ! -f "$OUT" ]
}

@test "catch-all 0.0.0.0/0 is rejected" {
	conf "API_URL='file://$FIX/api-catchall.json'"
	run_sync
	[ "$status" -eq 2 ]
	[ ! -f "$OUT" ]
}

@test "invalid octet is rejected" {
	conf "API_URL='file://$FIX/api-bad-cidr.json'"
	run_sync
	[ "$status" -eq 2 ]
}

@test "too few IPv4 ranges: exit 2" {
	conf "API_URL='file://$FIX/api-small.json'"
	run_sync
	[ "$status" -eq 2 ]
	[[ "$output" == *"too few IPv4"* ]]
}

@test "shrink guard blocks big drop, --force allows it" {
	seed_old_list 40
	conf
	run_sync
	[ "$status" -eq 2 ]
	[[ "$output" == *shrank* ]]
	run_sync --force
	[ "$status" -eq 0 ]
	[ "$(entries "$OUT")" -eq 22 ]
}

@test "CHECK_CMD failure rolls back to previous file, no reload" {
	seed_old_list 20
	cp "$OUT" "$T/before"
	conf "CHECK_CMD='false'"
	run_sync
	[ "$status" -eq 3 ]
	cmp "$OUT" "$T/before"
	[ ! -f "$T/reloaded" ]
}

@test "CHECK_CMD failure on first run removes the new file" {
	conf "CHECK_CMD='false'"
	run_sync
	[ "$status" -eq 3 ]
	[ ! -f "$OUT" ]
}

@test "CHECK_CMD sees the new file in place" {
	conf "CHECK_CMD='grep -qx 2c0f:f248::/32 $OUT'"
	run_sync
	[ "$status" -eq 0 ]
}

@test "RELOAD_CMD failure: exit 4, new list kept" {
	conf "RELOAD_CMD='false'"
	run_sync
	[ "$status" -eq 4 ]
	[ "$(entries "$OUT")" -eq 22 ]
}

@test "previous version kept as .prev" {
	seed_old_list 20
	cp "$OUT" "$T/before"
	conf
	run_sync
	[ "$status" -eq 0 ]
	cmp "$OUT.prev" "$T/before"
}

@test "dry-run shows diff and changes nothing" {
	seed_old_list 20
	cp "$OUT" "$T/before"
	conf
	run_sync --dry-run
	[ "$status" -eq 0 ]
	[[ "$output" == *"+173.245.48.0/20"* ]]
	cmp "$OUT" "$T/before"
	[ ! -f "$T/reloaded" ]
	[ ! -f "$OUT.prev" ]
}

@test "output mode is applied" {
	conf "OUTPUT_MODE=0640"
	run_sync
	[ "$status" -eq 0 ]
	[ "$(find "$OUT" -perm 0640 | wc -l | tr -d ' ')" -eq 1 ]
}

@test "missing explicit config: exit 1" {
	run "$SH" "$SCRIPT" -c "$T/nope.conf"
	[ "$status" -eq 1 ]
}

@test "world-writable config is refused" {
	conf
	chmod 666 "$T/conf"
	run_sync
	[ "$status" -eq 1 ]
	[[ "$output" == *world-writable* ]]
}

@test "missing output directory: exit 1" {
	conf "OUTPUT_FILE='$T/missing/dir/cf.lst'"
	run_sync
	[ "$status" -eq 1 ]
}

@test "no temp files left in output dir" {
	conf
	run_sync
	conf "CHECK_CMD='false'" "API_URL='file://$FIX/api-ok.json'"
	seed_old_list 20
	run_sync
	[ -z "$(find "$T/out" -name '.cf-ips-sync.*')" ]
}

@test "--version and --help" {
	run "$SH" "$SCRIPT" --version
	[ "$status" -eq 0 ]
	[[ "$output" == "cf-ips-sync 0.1.0" ]]
	run "$SH" "$SCRIPT" --help
	[ "$status" -eq 0 ]
	[[ "$output" == *"Exit codes"* ]]
}
