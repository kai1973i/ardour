#!/usr/bin/env bash
#
# bundle-ardour-for-wine.sh - assemble a runnable Windows tree from the waf
# build and the cross stack, in the layout Ardour expects on Windows.
#
#   tools/x-win/bundle-ardour-for-wine.sh [build-dir] [dest-dir]
#
# build-dir defaults to ./build, dest-dir to ./win-run/ardour.
#
# Ardour finds everything relative to the directory of its .exe:
# g_win32_get_package_installation_directory_of_module() turns <root>/bin into
# <root>, ardour_dll_directory() is then <root>/lib/ardour9 and
# windows_search_path() is <root>/share/ardour9
# (libs/ardour/filesystem_paths.cc).  So the tree is
#
#   bin/            the GUI executable, every shared library it imports and
#                   every import of the plugins in lib/ardour9 (the loader
#                   resolves those from the executable's directory)
#   lib/ardour9/    backends, surfaces, panners, vamp plugins, suil modules, LV2
#   lib/gtk-2.0/    the clearlooks theme engine GTK looks for there
#   share/ardour9/  data files, themes, icons and system_config
#
# This is the subset of tools/x-win/package.sh that a build host needs: no
# NSIS, no video tools, no bundled media.  Every non-system import is resolved
# by walking the import tables, and an import that neither the stack nor the
# toolchain provides is a hard error - it would be a missing DLL in the bundle
# that no later step could fix.  (build-demo.sh walks the same closure for the
# demo; the two are kept separate on purpose, the demo gate is green and proven
# and should not move because Ardour needs a different tree layout.)

set -Eeuo pipefail
# With -E the trap also fires inside functions and subshells, so a silent exit
# tells which command produced it instead of just "exit code 1".
trap 'printf "bundle-ardour-for-wine: failed at line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=tools/x-win/cross-env.sh
. "$here/cross-env.sh"

build=${1:-$PWD/build}
dest=${2:-$PWD/win-run/ardour}
objdump=${OBJDUMP:-$CROSS_TRIPLET-objdump}
# `waf install --destdir=DIR` installs into DIR<prefix>, not into the prefix
# itself, so the installed data is looked up there when DIR is given.
data_root="${ARDOUR_INSTALL_DESTDIR:-}$WIN_STACK_PREFIX"

die() {
	printf 'bundle-ardour-for-wine: %s\n' "$*" >&2
	exit 1
}

[ -d "$build" ] || die "no build tree at $build (configure and build first)"
[ -d "$data_root/share/ardour9" ] ||
	die "no installed data in $data_root/share/ardour9 (run ./waf install first)"

exe=$(ls -t "$build"/gtk2_ardour/ardour-*.exe 2>/dev/null | head -1) || true
[ -n "${exe:-}" ] || die "no ardour-*.exe in $build/gtk2_ardour"

# DLLs Windows itself provides: never bundled, never reported as missing.
system_dlls="advapi32.dll avrt.dll bcrypt.dll cfgmgr32.dll comctl32.dll
	comdlg32.dll crypt32.dll d2d1.dll dbghelp.dll dnsapi.dll dwmapi.dll
	dwrite.dll gdi32.dll glu32.dll imm32.dll iphlpapi.dll kernel32.dll mpr.dll
	msacm32.dll msimg32.dll msvcrt.dll netapi32.dll ntdll.dll ole32.dll
	oleaut32.dll opengl32.dll psapi.dll secur32.dll setupapi.dll shcore.dll
	shell32.dll shlwapi.dll urlmon.dll user32.dll userenv.dll uxtheme.dll
	version.dll winhttp.dll wininet.dll winmm.dll winspool.drv
	windowscodecs.dll wldap32.dll ws2_32.dll wsock32.dll wtsapi32.dll"

normal_system=" $(printf '%s' "$system_dlls" | tr -s ' \t\n' ' ') "

# find_dll NAME - print the path of a DLL the toolchain or the stack ships.
find_dll() {
	local name=$1 candidate

	candidate=$("$CC" -print-file-name="$name")
	if [ -f "$candidate" ]; then
		printf '%s\n' "$candidate"
		return 0
	fi
	for candidate in "$WIN_STACK_PREFIX/bin/$name" "$WIN_STACK_PREFIX/lib/$name" \
		"$WIN_STACK_HOST/bin/$name"; do
		if [ -f "$candidate" ]; then
			printf '%s\n' "$candidate"
			return 0
		fi
	done
	return 1
}

# bundle_dlls INTO SCAN... - complete INTO with every non-system import of the
# PE files below SCAN (directories are searched, so the plugin directories in
# lib/ardour9 are included), in rounds: a copied DLL brings its own imports.
# Everything lands in INTO, because that is where the Windows loader looks for
# the dependencies of a module it was told to load by path - the portaudio
# backend in lib/ardour9/backends needs libportaudio.dll from bin/, and a walk
# that only looked at bin/ never noticed it.
bundle_dlls() {
	local into=$1 round=0 added pe dll path unresolved=0
	local -a pes
	local root f
	shift

	while [ "$round" -lt 20 ]; do
		added=0
		pes=()
		for root in "$@"; do
			[ -d "$root" ] || continue
			while IFS= read -r f; do
				pes+=("$f")
			done < <(find "$root" -type f \( -name '*.exe' -o -name '*.dll' \))
		done
		for pe in "${pes[@]}"; do
			while IFS= read -r dll; do
				if [ -f "$into/$dll" ]; then
					continue
				fi
				if path=$(find_dll "$dll"); then
					cp -f "$path" "$into/$dll"
					printf 'import: %s <- %s\n' "$dll" "$(basename "$pe")"
					added=1
					continue
				fi
				case "$normal_system" in
				*" ${dll,,} "*) ;;
				*)
					printf 'bundle-ardour-for-wine: unresolved import %s of %s\n' \
						"$dll" "$(basename "$pe")" >&2
					# A library whose installed name differs from the name its own
					# import libraries record (libogg.dll vs ogg.dll) looks exactly
					# like this, so show what the stack does have.
					find "$WIN_STACK_PREFIX" -maxdepth 2 -iname "*${dll%.dll}*" \
						-type f >&2 || true
					unresolved=1
					;;
				esac
			done < <("$objdump" -p "$pe" | sed -n 's/^[[:space:]]*DLL Name: //p')
		done
		if [ "$added" = 0 ]; then
			break
		fi
		round=$((round + 1))
	done
	[ "$unresolved" = 0 ]
}

rm -rf "$dest"
mkdir -p "$dest/bin" \
	"$dest/lib/ardour9/backends" "$dest/lib/ardour9/surfaces" \
	"$dest/lib/ardour9/panners" "$dest/lib/ardour9/vamp" \
	"$dest/lib/ardour9/suil" "$dest/share"

cp -f "$exe" "$dest/bin/"

# Dynamically loaded plugins keep their own directories ...
for kind in backends surfaces panners; do
	find "$build/libs/$kind" -type f -name '*.dll' \
		-exec cp -f {} "$dest/lib/ardour9/$kind/" \; 2>/dev/null || true
done
find "$build/libs/vamp-plugins" -type f -name '*ardourvampplugins*.dll' \
	-exec cp -f {} "$dest/lib/ardour9/vamp/libardourvampplugins.dll" \; 2>/dev/null || true
find "$build/libs/vamp-pyin" -type f -name '*ardourvamppyin*.dll' \
	-exec cp -f {} "$dest/lib/ardour9/vamp/libardourvamppyin.dll" \; 2>/dev/null || true
find "$build/libs/tk/suil" -type f -name '*win_in_gtk2*.dll' \
	-exec cp -f {} "$dest/lib/ardour9/suil/" \; 2>/dev/null || true
if [ -d "$build/libs/LV2" ]; then
	cp -a "$build/libs/LV2" "$dest/lib/ardour9/"
fi

# ... everything else is a shared library of the program itself and belongs
# next to the executable, where Wine's loader looks first.
find "$build/libs" -type f -name '*.dll' \
	! -path "$build/libs/backends/*" \
	! -path "$build/libs/surfaces/*" \
	! -path "$build/libs/panners/*" \
	! -path "$build/libs/vamp-plugins/*" \
	! -path "$build/libs/vamp-pyin/*" \
	! -path '*.lv2/*' \
	-exec cp -f {} "$dest/bin/" \;

# Data files and the system configuration waf installed into the prefix.
cp -a "$data_root/share/ardour9/." "$dest/share/ardour9/"
if [ -d "$data_root/etc/ardour9" ]; then
	cp -a "$data_root/etc/ardour9/." "$dest/share/ardour9/"
fi
if [ -d "$WIN_STACK_PREFIX/share/locale" ]; then
	cp -a "$WIN_STACK_PREFIX/share/locale" "$dest/share/"
fi

# GTK2 looks for theme engines below <root>/lib/gtk-2.0: _gtk_get_libdir ()
# in libs/tk/ytk/gtkmain.c derives <root> from the directory of the ytk DLL
# (bin/ here) and appends lib, and _gtk_get_module_path () appends
# gtk-2.0/engines.  Ardour's themes ask for the "clearlooks" engine
# (gtk2_ardour/clearlooks.rc.in), and tools/x-win/package.sh ships the same
# engine under the same name - without it the start reports a module that
# cannot be located, which is a missing library, not a theme choice.
mkdir -p "$dest/lib/gtk-2.0/engines"
engine=$(ls -t "$build"/libs/clearlooks-newer/*.dll 2>/dev/null | head -1) || true
[ -n "${engine:-}" ] ||
	die "no clearlooks theme engine in $build/libs/clearlooks-newer"
# g_module_build_path () asks for libclearlooks.dll first, so the .la form
# (package.sh's name, because its NSIS tree has no .dll there) is not needed:
# the libtool cleanup below would delete it again anyway.
cp -f "$engine" "$dest/lib/gtk-2.0/engines/libclearlooks.dll"

printf '\n-- imports resolved into bin/ --\n'
bundle_dlls "$dest/bin" "$dest/bin" "$dest/lib" ||
	die "the bundle has imports that nothing provides"

# Import libraries and libtool archives are build leftovers, not runtime files.
find "$dest" \( -name '*.dll.a' -o -name '*.la' \) -delete

printf '\n-- bundle layout --\n'
printf 'executable: %s\n' "$(basename "$exe")"
printf 'bin/            %s files\n' "$(find "$dest/bin" -maxdepth 1 -type f | wc -l)"
printf 'lib/ardour9/    %s files\n' "$(find "$dest/lib" -type f | wc -l)"
printf 'lib/gtk-2.0/    %s theme engine file(s)\n' \
	"$(find "$dest/lib/gtk-2.0" -type f | wc -l)"
printf 'share/ardour9/  %s files (from %s)\n' \
	"$(find "$dest/share" -type f | wc -l)" "$data_root/share/ardour9"
# The size is information for the log, not a condition of the bundle.
du -sh "$dest" || printf 'bundle-ardour-for-wine: du could not read every file\n' >&2
printf 'bundle-ardour-for-wine: %s is complete\n' "$dest"
