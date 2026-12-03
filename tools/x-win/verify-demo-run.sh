#!/usr/bin/env bash
#
# verify-demo-run.sh - run the built demo under Wine and check the evidence.
#
#   tools/x-win/verify-demo-run.sh [demo-dir] [ticks]
#
# demo-dir defaults to $CROSS_BUILD/demo (see cross-env.sh), ticks to 150.
# Needs wine64 on PATH (Wine 10 is what this was verified with) and a display;
# CI wraps the call in xvfb-run.  This is the gate for the claim "the demo
# really runs": exit status, the gio-written report and its fields.
#
#   DEMO_SCREENSHOT=<file.xwd>   grab the X root window while the window is up
#   DEMO_SCREENSHOT_DELAY=<secs> wait before the grab (default 2)
#
# The xwd is left unconverted; the caller turns it into a PNG (netpbm).

set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=tools/x-win/cross-env.sh
. "$here/cross-env.sh"

dir=${1:-${CROSS_BUILD}/demo}
ticks=${2:-150}
exe=$dir/demo.exe
log=$dir/demo-stack.log

die() {
	printf 'verify-demo-run: %s\n' "$*" >&2
	exit 1
}

[ -f "$exe" ] || die "missing $exe (build it with tools/x-win/build-demo.sh)"
command -v wine64 >/dev/null 2>&1 ||
	die "wine64 is not on PATH; Wine 10 is the runtime this was verified with"
[ -n "${DISPLAY:-}" ] || die "no DISPLAY; run me under xvfb-run"
if [ -n "${DEMO_SCREENSHOT:-}" ]; then
	command -v xwd >/dev/null 2>&1 || die "DEMO_SCREENSHOT set, but xwd is missing"
fi

export WINEDEBUG=${WINEDEBUG:--all}
export WINEPREFIX=${WINEPREFIX:-$HOME/.wine-demo}

# The first run in a fresh prefix spends its whole time installing wine.inf and
# can sit there for minutes, during which the application never starts. Give
# that installation a bounded warm-up and shut the leftover server down; the
# prefix is usable after a few seconds even though wineboot does not return.
if [ ! -f "$WINEPREFIX/system.reg" ]; then
	printf 'verify-demo-run: preparing %s (bounded warm-up)\n' "$WINEPREFIX"
	timeout "${WINE_WARMUP_SECONDS:-90}" wine64 wineboot -u >/dev/null 2>&1 ||
		printf 'verify-demo-run: wineboot did not finish, continuing anyway\n' >&2
	command -v wineserver >/dev/null 2>&1 && wineserver -k 2>/dev/null || true
	sleep "${WINE_WARMUP_SETTLE:-2}"
fi

rm -f "$log"

status=0
if [ -n "${DEMO_SCREENSHOT:-}" ]; then
	timeout 300 wine64 "$exe" --self-test="$ticks" &
	wine_pid=$!
	sleep "${DEMO_SCREENSHOT_DELAY:-2}"
	xwd -root -silent >"$DEMO_SCREENSHOT" ||
		printf 'verify-demo-run: xwd could not grab the screen\n' >&2
	wait "$wine_pid" || status=$?
else
	timeout 300 wine64 "$exe" --self-test="$ticks" || status=$?
fi

printf 'verify-demo-run: demo.exe exit status %d\n' "$status"
[ -f "$log" ] || die "the report $log was not written"
printf '\n-- %s --\n' "$log"
cat "$log"
printf -- '-- end of report --\n\n'
[ "$status" -eq 0 ] || die "demo.exe exited with status $status"

fail=0
want() {
	grep -qxF -- "$1" "$log" || {
		printf 'verify-demo-run: missing line: %s\n' "$1" >&2
		fail=1
	}
}

want "mode: self-test"
want "timer ticks: $ticks"
want "paints: $ticks (cairo errors: 0)"
want "last cairo status: no error has occurred"
want "frames drawn: $ticks"
grep -qE '^glib +[0-9]+\.[0-9]+\.[0-9]+$' "$log" || {
	printf 'verify-demo-run: no glib version in the report\n' >&2
	fail=1
}
grep -qE '^cairo +[0-9]+\.[0-9]+\.[0-9]+$' "$log" || {
	printf 'verify-demo-run: no cairo version in the report\n' >&2
	fail=1
}

[ "$fail" -eq 0 ] || die "the run does not match the expected evidence"
printf 'verify-demo-run: ok - %s timer ticks, %s paints, glib and cairo recorded\n' \
	"$ticks" "$ticks"
