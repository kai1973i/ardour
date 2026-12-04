#!/usr/bin/env bash
#
# verify-ardour-run.sh - start the cross-built Ardour under Wine and decide
# PASS/FAIL from what the process actually does.
#
#   tools/x-win/verify-ardour-run.sh [bundle-dir] [log-file]
#
# bundle-dir defaults to ./win-run/ardour (see bundle-ardour-for-wine.sh), the
# log to ./win-run/wine-ardour.log.  Needs wine64 on PATH and a display; CI
# wraps the call in xvfb-run.
#
# Two pieces of evidence are demanded (AGENTS.md B5 - the binary has to run,
# linking is not enough):
#
#  1. `ardour-*.exe --version` runs, prints its banner and exits 0.  That is a
#     real process with a real exit status: Wine resolved every import, the
#     CRT started, main() ran.
#  2. `ardour-*.exe --no-splash` is started for real.  It passes when the
#     process is still alive while it reports, on its own output,
#         Loading system configuration file <bundle>/share/ardour9/system_config
#     (it found its bundle) and one of the GUI markers around the session
#     window (`Detecting Audio/MIDI Devices`).  Then the check terminates it -
#     a session window that waits for a user is not an exit status.
#
# A run that only produces Wine loader noise, exits by itself, or never gets
# past the banner fails the step.  The log holds everything: Wine's own channel
# output (WINEDEBUG), the program's output, the window list under Xvfb and the
# files Ardour wrote into its %APPDATA% directory.
#
# Output redirection: a subsystem:windows binary under Wine does not always get
# a usable stdout.  The run therefore has a second mode that lets cmd.exe
# redirect the program's own stdout/stderr into a file inside the prefix; it is
# used when the first mode produced no output at all.

set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=tools/x-win/cross-env.sh
. "$here/cross-env.sh"

bundle=${1:-$PWD/win-run/ardour}
log=${2:-$PWD/win-run/wine-ardour.log}
timeout_seconds=${ARDOUR_WINE_TIMEOUT:-240}
settle=${ARDOUR_WINE_SETTLE:-8}

exe=$(ls -t "$bundle"/bin/ardour-*.exe 2>/dev/null | head -1) || true
prefix=${WINEPREFIX:-$HOME/.wine-ardour}
export WINEPREFIX=$prefix
# Only the module loader channel: a missing DLL must show up as a line in the
# log instead of an unexplained exit, and nothing else is worth the noise.
export WINEDEBUG=${WINEDEBUG:-err+module}

cfg_marker='Loading system configuration file'
gui_markers=('Detecting Audio/MIDI Devices' 'Audio/MIDI Devices detection complete')
# Only failures to load count as fatal.  A missing audio device is not one of
# them: Wine has no sound card here, Ardour says so and opens its engine dialog,
# and the startup markers above have already proven that the program runs.
# The clearlooks engine belongs to this class: Ardour's theme names it, GTK
# searches <root>/lib/gtk-2.0/engines and reports the module as not located,
# which is exactly the missing library this gate is meant to catch.
# Every [ERROR] line is printed as evidence below, whatever its kind.
fatal_markers=('err:module:import_dll' 'Unhandled exception' 'wine: cannot find'
	'wine: failed to load' 'cannot open shared object'
	'Unable to locate theme engine'
	'Ardour: [ERROR]: AudioEngine: cannot load module')

die() {
	printf 'verify-ardour-run: %s\n' "$*" >&2
	[ -f "$log" ] && { printf '\n-- last 40 lines of %s --\n' "$log" >&2;
		tail -40 "$log" >&2; }
	exit 1
}

note() {
	printf '%s\n' "$*" | tee -a "$log"
}

# unix_to_win PATH - the Z: drive is the Unix root in every Wine prefix.
unix_to_win() {
	printf 'Z:%s' "$(printf '%s' "$1" | tr '/' '\\')"
}

[ -n "${exe:-}" ] || die "no ardour-*.exe in $bundle/bin (run bundle-ardour-for-wine.sh)"
command -v wine64 >/dev/null 2>&1 || die "wine64 is not on PATH"
[ -n "${DISPLAY:-}" ] || die "no DISPLAY; run me under xvfb-run"
mkdir -p "$(dirname -- "$log")" win-run
: >"$log"

note "verify-ardour-run: executable $exe"
note "verify-ardour-run: wine $(wine64 --version 2>&1)"
note "verify-ardour-run: WINEPREFIX $WINEPREFIX, WINEDEBUG $WINEDEBUG"

# The first start in a fresh prefix installs wine.inf and can sit there for
# minutes; give that a bounded warm-up and shut the server down again.
if [ ! -f "$prefix/system.reg" ]; then
	note "verify-ardour-run: preparing $prefix (bounded warm-up)"
	timeout "${WINE_WARMUP_SECONDS:-120}" wine64 wineboot -u >/dev/null 2>&1 ||
		note "verify-ardour-run: wineboot did not finish, continuing anyway"
	command -v wineserver >/dev/null 2>&1 && wineserver -k 2>/dev/null || true
	sleep "${WINE_WARMUP_SETTLE:-2}"
fi

# ---- 1. the version probe: a process with a real exit status ----------------
note ''
note '===== ardour --version ====='
if timeout 180 wine64 "$exe" --version >>"$log" 2>&1; then
	version_status=0
else
	version_status=$?
fi
note "verify-ardour-run: --version exit status $version_status"

# A subsystem:windows binary does not always inherit a usable stdout from Wine.
# If the banner is missing although the probe succeeded, let cmd.exe write the
# program's output into a file inside the prefix and read that instead.
if ! grep -qF -- '(built using' "$log"; then
	note 'verify-ardour-run: no banner on stdio, repeating with cmd.exe redirection'
	version_file=$PWD/win-run/wine-version-cmd.log
	rm -f "$version_file"
	timeout 180 wine64 cmd /c \
		"$(unix_to_win "$exe") --version > $(unix_to_win "$version_file") 2>&1" \
		>>"$log" 2>&1 || true
	if [ -f "$version_file" ]; then
		cat "$version_file" >>"$log"
	fi
fi

[ "$version_status" -eq 0 ] ||
	die "--version exited with status $version_status; the binary does not even start"
grep -qF -- '(built using' "$log" ||
	die "--version printed no version banner, on stdio or through cmd.exe"

# ---- 2. the program itself --------------------------------------------------
gui_ok=0
attempt=direct
while :; do
	note ''
	note "===== ardour --no-splash (attempt: $attempt) ====="
	before=$(wc -c <"$log")
	watch=$log
	case $attempt in
	direct)
		timeout --signal=TERM 300 wine64 "$exe" --no-splash >>"$log" 2>&1 &
		;;
	cmd)
		watch=$PWD/win-run/wine-stdout-cmd.log
		rm -f "$watch"
		timeout --signal=TERM 300 wine64 cmd /c \
			"$(unix_to_win "$exe") --no-splash > $(unix_to_win "$watch") 2>&1" \
			>>"$log" 2>&1 &
		;;
	esac
	run_pid=$!

	seen_cfg=0
	seen_gui=0
	ended=0
	status=0
	deadline=$((SECONDS + timeout_seconds))
	while [ "$SECONDS" -lt "$deadline" ]; do
		if [ -f "$watch" ]; then
			if grep -qF -- "$cfg_marker" "$watch"; then
				seen_cfg=1
			fi
			for marker in "${gui_markers[@]}"; do
				if grep -qF -- "$marker" "$watch"; then
					seen_gui=1
				fi
			done
			if [ "$seen_cfg" = 1 ] && [ "$seen_gui" = 1 ]; then
				break
			fi
		fi
		if ! kill -0 "$run_pid" 2>/dev/null; then
			ended=1
			wait "$run_pid" || status=$?
			break
		fi
		sleep 2
	done

	if [ "$seen_cfg" = 1 ] && [ "$seen_gui" = 1 ]; then
		sleep "$settle"
		gui_ok=1
	fi

	kill "$run_pid" 2>/dev/null || true
	command -v wineserver >/dev/null 2>&1 && wineserver -k 2>/dev/null || true
	wait "$run_pid" 2>/dev/null || true

	if [ "$gui_ok" = 1 ]; then
		break
	fi

	# Nothing at all on the program's stdio, but the process was alive: the GUI
	# subsystem binary got no usable stdout.  Let cmd.exe redirect it instead.
	if [ "$attempt" = direct ] && [ "$ended" = 0 ] &&
		[ "$(wc -c <"$log")" -eq "$before" ]; then
		note "verify-ardour-run: no output on stdio, repeating with cmd.exe redirection"
		attempt=cmd
		continue
	fi
	break
done

# ---- evidence ---------------------------------------------------------------
note ''
note '-- version banner --'
grep -m1 -F -- '(built using' "$log" | sed 's/^/  /' || true

if [ "$gui_ok" = 1 ]; then
	note ''
	note '-- startup markers --'
	grep -m1 -F -- "$cfg_marker" "$watch" | sed 's/^/  /' || true
	for marker in "${gui_markers[@]}"; do
		grep -m1 -F -- "$marker" "$watch" | sed 's/^/  /' || true
	done

	note ''
	note '-- error lines (not fatal unless they are load failures) --'
	grep -F -- 'Ardour: [ERROR]' "$watch" | sed 's/^/  /' ||
		note '  (none)'

	note ''
	note '-- windows under Xvfb --'
	if command -v xwininfo >/dev/null 2>&1; then
		xwininfo -root -tree 2>/dev/null | grep -i 'ardour' | sed 's/^/  /' ||
			note '  (no window titled Ardour listed; the X server may have been slow)'
	else
		note '  (xwininfo not installed)'
	fi

	note ''
	note '-- files Ardour wrote --'
	find "$prefix/drive_c/users" -maxdepth 6 -name 'Ardour*' -print 2>/dev/null |
		sed 's/^/  /' || true
fi

# ---- verdict ----------------------------------------------------------------
note ''
fatal=''
if [ -f "$watch" ]; then
	for marker in "${fatal_markers[@]}"; do
		if grep -qF -- "$marker" "$watch"; then
			fatal=$marker
			break
		fi
	done
fi

if [ "$gui_ok" = 1 ] && [ -z "$fatal" ]; then
	note "PASS: the built Ardour starts under Wine"
	note "  --version: exit status $version_status, banner printed"
	note "  GUI: process alive when '$cfg_marker' and '${gui_markers[0]}' appeared,"
	note "       then terminated by the check (a waiting session window has no exit status)"
	note "  log: $log"
	exit 0
fi

if [ -n "$fatal" ]; then
	note "FAIL: the run hit '$fatal'"
else
	note "FAIL: the run never reported '$cfg_marker' and '${gui_markers[0]}'"
	note "      within ${timeout_seconds}s (attempt: $attempt, process ended on its own: $ended)"
fi
note ''
note '-- last 60 lines --'
tail -60 "$watch" | sed 's/^/  /'
exit 1
