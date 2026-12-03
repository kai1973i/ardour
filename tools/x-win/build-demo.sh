#!/usr/bin/env bash
#
# build-demo.sh - build the demo application for Windows against the cross
# stack, bundle the DLLs it imports and print the evidence (AGENTS.md B11).
#
#   tools/x-win/build-demo.sh [output-dir]     # default: $CROSS_BUILD/demo
#
# The result runs unchanged in a Windows session; on a Linux host Wine 10 plus
# an X server is enough (see WINDOWS-CROSSBUILD.md, "Running it on the build
# host").  demo.exe --self-test[=N] runs N timer ticks and then closes itself.
#
# Input: the stack in $WIN_STACK_PREFIX (glib, gobject, gio, cairo) and the
# mingw-w64 toolchain from tools/x-win/stack-build.sh.  Nothing is downloaded
# and nothing is installed outside the output directory.
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
root=$(cd -- "$here/../.." && pwd)

# shellcheck source=tools/x-win/cross-env.sh
. "$root/tools/x-win/cross-env.sh"

out=${1:-${DEMO_OUT:-$CROSS_BUILD/demo}}
source_file=$here/demo/demo.c
exe=$out/demo.exe
objdump=${OBJDUMP:-$CROSS_TRIPLET-objdump}

# DLLs that Windows itself provides; they are never bundled and never missed.
system_dlls="advapi32.dll bcrypt.dll cfgmgr32.dll comctl32.dll comdlg32.dll
	crypt32.dll d2d1.dll dnsapi.dll dwmapi.dll dwrite.dll gdi32.dll imm32.dll
	iphlpapi.dll kernel32.dll mpr.dll msimg32.dll msvcrt.dll netapi32.dll
	ntdll.dll ole32.dll oleaut32.dll opengl32.dll psapi.dll secur32.dll
	setupapi.dll shcore.dll shell32.dll shlwapi.dll user32.dll userenv.dll
	uxtheme.dll version.dll winhttp.dll wininet.dll winmm.dll winspool.drv
	windowscodecs.dll wldap32.dll ws2_32.dll wtsapi32.dll"

die() {
	printf 'build-demo: %s\n' "$*" >&2
	exit 1
}

# find_dll NAME - print the path of a DLL the toolchain or the stack ships.
find_dll() {
	local name=$1 candidate

	candidate=$("$CC" -print-file-name="$name")
	if [ -f "$candidate" ]; then
		printf '%s\n' "$candidate"
		return 0
	fi
	for candidate in "$WIN_STACK_PREFIX/bin/$name" "$WIN_STACK_HOST/bin/$name"; do
		if [ -f "$candidate" ]; then
			printf '%s\n' "$candidate"
			return 0
		fi
	done
	return 1
}

# bundle_dlls - copy every non-system import of $exe and of the copied DLLs
# next to the executable, until nothing new appears.
bundle_dlls() {
	local round=0 added pe dll path

	while [ "$round" -lt 20 ]; do
		added=0
		for pe in "$out"/*.exe "$out"/*.dll; do
			[ -f "$pe" ] || continue
			while IFS= read -r dll; do
				[ -f "$out/$dll" ] && continue
				if path=$(find_dll "$dll"); then
					cp -f "$path" "$out/$dll"
					added=1
					continue
				fi
				case " $normal_system " in
					*" ${dll,,} "*) ;;
					*) printf '%s <- %s\n' "$dll" "$(basename "$pe")" \
							>>"$unresolved" ;;
				esac
						 done < <("$objdump" -p "$pe" |
				sed -n 's/^[[:space:]]*DLL Name: //p')
		done
		if [ "$added" = 0 ]; then
			break
		fi
		round=$((round + 1))
	done
}

[ -f "$source_file" ] || die "missing $source_file"
command -v pkg-config >/dev/null 2>&1 || die "pkg-config not found"
pkg-config --exists glib-2.0 gio-2.0 cairo ||
	die "glib/gio/cairo not in $WIN_STACK_PREFIX - build the stack first"

read -r -a cflags <<<"$(pkg-config --cflags glib-2.0 gio-2.0 cairo)"
read -r -a libs <<<"$(pkg-config --libs glib-2.0 gio-2.0 cairo)"
read -r -a base_cflags <<<"${CFLAGS:-}"
read -r -a runtime_flags <<<"${RUNTIME_LINK_FLAGS:-}"
normal_system=$(printf '%s' "$system_dlls" | tr -s ' \t\n' ' ')
unresolved=$(mktemp)
trap 'rm -f "$unresolved"' EXIT

mkdir -p "$out"
rm -f "$out"/*.dll "$out"/*.log "$out/demo.exe"

"$CC" "${base_cflags[@]}" "${cflags[@]}" -mwindows \
	-o "$exe" "$source_file" "${libs[@]}" "${runtime_flags[@]}" -lm

bundle_dlls

if [ -s "$unresolved" ]; then
	sort -u "$unresolved" | while IFS= read -r line; do
		printf 'build-demo: unresolved import: %s\n' "$line" >&2
	done
	die "the application needs DLLs the stack does not provide"
fi

printf '\n== %s ==\n' "$exe"
file "$exe"

printf '\n== imports of the executable ==\n'
"$objdump" -p "$exe" | sed -n 's/^[[:space:]]*DLL Name: /  /p'

printf '\n== bundled next to it (%s) ==\n' "$out"
(cd "$out" && ls -1)

printf '\n== stack DLLs are PE32+ x86-64 ==\n'
file "$out"/libglib-2.0-0.dll "$out"/libcairo-2.dll 2>/dev/null ||
	die "the expected stack DLLs are not in $out"
