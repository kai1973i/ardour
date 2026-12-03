#!/usr/bin/env bash
#
# stack-build.sh - build the dependency stack for the MSYS2-free
# Linux -> Windows x86_64 cross build of Ardour.
#
# This is scaffolding: it pins the library order, sources and build recipes so
# the work is reproducible. It does NOT prove that any recipe works - no full
# build has been run yet. Expect to adjust configure/meson arguments while
# walking through the milestones in PLAN.md.
#
#   tools/x-win/stack-build.sh                 # --plan: print the pinned order
#   tools/x-win/stack-build.sh --list          # names, versions and sources
#   tools/x-win/stack-build.sh --fetch         # download and checksum sources
#   tools/x-win/stack-build.sh --build glib pango
#   tools/x-win/stack-build.sh --all --confirm-all
#
# Options:
#   --allow-unpinned   proceed although a SHA256 is still empty (TODO.md)
#   --confirm-all      required for --all, so a full run is never accidental
#   -j, --jobs N       parallel jobs (default: $CROSS_JOBS from cross-env.sh)
#
# Source: cross-env.sh must be sourced by this script's environment, it is
# sourced below. Target stack: $WIN_STACK_PREFIX, builds: $CROSS_BUILD,
# sources: $CROSS_SRC, logs: $CROSS_LOG.
#
# Rules that apply: AGENTS.md (B1-B8). Pins are start values, not verified.

set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# shellcheck source=tools/x-win/cross-env.sh
. "$script_dir/cross-env.sh"

CROSS_MESON_FILE="$CROSS_BUILD/mingw-cross.ini"

usage() {
	cat <<'EOF'
usage: stack-build.sh [--plan|--list|--fetch|--build NAME...|--all] [OPTIONS]

  --plan            print the pinned build order (default)
  --list            print library names, versions and source URLs
  --fetch           download sources and verify checksums
  --build NAME...   fetch and build the named libraries
  --all             fetch and build every required library

  --allow-unpinned  continue although a pin has no SHA256 yet
  --confirm-all     required together with --all
  -j, --jobs N      parallel build jobs
  -h, --help        this text

Libraries are built in the order of the table below; the order is the
dependency order. See PLAN.md for the milestone mapping.
EOF
}

# ---------------------------------------------------------------------------
# pinned library table
#
#   name | version | build system | stage | kind | source URL | sha256 | args
#
# kind: required (part of --all), optional (only when named explicitly)
# build system: autotools, meson, cmake, waf, custom
#
# The pins are start values (see NOTES.md) and carry no checksum yet; fill the
# sha256 column on the first --fetch and then drop --allow-unpinned.
# ---------------------------------------------------------------------------
libraries() {
	cat <<'TABLE'
# -- base: C runtime support and GLib -------------------------------------
zlib|1.3.1|cmake|base|required|https://zlib.net/fossils/zlib-1.3.1.tar.gz||-DZLIB_BUILD_EXAMPLES=OFF
libffi|3.4.6|autotools|base|required|https://github.com/libffi/libffi/releases/download/v3.4.6/libffi-3.4.6.tar.gz||
pcre2|10.44|cmake|base|required|https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.44/pcre2-10.44.tar.bz2||-DPCRE2_BUILD_PCRE2_16=OFF -DPCRE2_BUILD_PCRE2_32=OFF -DPCRE2_SUPPORT_JIT=ON -DPCRE2_BUILD_TESTS=OFF
libiconv|1.17|autotools|base|required|https://ftp.gnu.org/pub/gnu/libiconv/libiconv-1.17.tar.gz||
gettext|0.22.5|autotools|base|required|https://ftp.gnu.org/pub/gnu/gettext/gettext-0.22.5.tar.gz||--disable-java --disable-csharp --disable-rpath --without-emacs
expat|2.6.3|cmake|base|required|https://github.com/libexpat/libexpat/releases/download/R_2_6_3/expat-2.6.3.tar.gz||-DEXPAT_BUILD_EXAMPLES=OFF -DEXPAT_BUILD_TESTS=OFF -DEXPAT_BUILD_TOOLS=OFF
libxml2|2.13.4|autotools|base|required|https://download.gnome.org/sources/libxml2/2.13/libxml2-2.13.4.tar.xz||--without-python --without-lzma
glib|2.80.4|meson|base|required|https://download.gnome.org/sources/glib/2.80/glib-2.80.4.tar.xz||-Dtests=false -Dinstalled_tests=false -Ddocumentation=false -Dman=false -Dselinux=disabled -Dlibmount=disabled
# -- graphics: what ytk/ydk/ydk-pixbuf need -------------------------------
libpng|1.6.43|cmake|graphics|required|https://download.sourceforge.net/libpng/libpng-1.6.43.tar.gz||-DPNG_SHARED=ON -DPNG_STATIC=OFF -DPNG_TESTS=OFF
libjpeg-turbo|3.0.3|cmake|graphics|required|https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.0.3/libjpeg-turbo-3.0.3.tar.gz||-DENABLE_SHARED=ON -DENABLE_STATIC=OFF
freetype|2.13.3|cmake|graphics|required|https://download.savannah.gnu.org/releases/freetype/freetype-2.13.3.tar.xz||-DBUILD_SHARED_LIBS=ON -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_BROTLI=ON
harfbuzz|9.0.0|meson|graphics|required|https://github.com/harfbuzz/harfbuzz/releases/download/9.0.0/harfbuzz-9.0.0.tar.xz||-Dtests=disabled -Ddocs=disabled -Dutilities=disabled -Dicu=disabled
fribidi|1.0.15|meson|graphics|required|https://github.com/fribidi/fribidi/releases/download/v1.0.15/fribidi-1.0.15.tar.xz||-Ddocs=false -Dbin=false -Dtests=false
fontconfig|2.15.0|meson|graphics|required|https://www.freedesktop.org/software/fontconfig/release/fontconfig-2.15.0.tar.xz||-Dtests=disabled -Dtools=disabled
pixman|0.43.4|meson|graphics|required|https://cairographics.org/releases/pixman-0.43.4.tar.gz||-Dtests=disabled -Ddemos=disabled
cairo|1.18.0|meson|graphics|required|https://cairographics.org/releases/cairo-1.18.0.tar.xz||-Dxlib=disabled -Dxcb=disabled -Dwin32=enabled -Dtests=disabled
pango|1.54.0|meson|graphics|required|https://download.gnome.org/sources/pango/1.54/pango-1.54.0.tar.xz||-Dintrospection=disabled -Dbuild-testsuite=false -Dbuild-examples=false
# -- bindings: C++ layer used by Ardour's ytkmm/ydkmm --------------------
libsigc++|2.12.1|meson|bindings|required|https://download.gnome.org/sources/libsigc++/2.12/libsigc++-2.12.1.tar.xz||-Dbuild-examples=false -Dbuild-tests=false -Dmaintainer-mode=false
glibmm|2.66.5|meson|bindings|required|https://download.gnome.org/sources/glibmm/2.66/glibmm-2.66.5.tar.xz||-Dbuild-examples=false -Dbuild-tests=false -Dbuild-documentation=false
cairomm|1.14.5|meson|bindings|required|https://cairographics.org/releases/cairomm-1.14.5.tar.xz||-Dbuild-examples=false -Dbuild-tests=false -Dbuild-documentation=false
pangomm|2.46.4|meson|bindings|required|https://download.gnome.org/sources/pangomm/2.46/pangomm-2.46.4.tar.xz||-Dbuild-examples=false -Dbuild-tests=false -Dbuild-documentation=false
boost|1.86.0|custom|bindings|required|https://archives.boost.io/release/1.86.0/source/boost_1_86_0.tar.bz2||
# -- audio: I/O and file formats ------------------------------------------
libogg|1.3.5|cmake|audio|required|https://downloads.xiph.org/releases/ogg/libogg-1.3.5.tar.xz||-DBUILD_TESTING=OFF
libvorbis|1.3.7|cmake|audio|required|https://downloads.xiph.org/releases/vorbis/libvorbis-1.3.7.tar.xz||-DBUILD_TESTING=OFF
flac|1.4.3|cmake|audio|required|https://downloads.xiph.org/releases/flac/flac-1.4.3.tar.xz||-DBUILD_TESTING=OFF -DBUILD_PROGRAMS=OFF -DBUILD_EXAMPLES=OFF -DWITH_OGG=ON
libsndfile|1.2.2|cmake|audio|required|https://github.com/libsndfile/libsndfile/releases/download/1.2.2/libsndfile-1.2.2.tar.xz||-DBUILD_PROGRAMS=OFF -DBUILD_EXAMPLES=OFF -DBUILD_TESTING=OFF
libsamplerate|0.2.2|cmake|audio|required|https://github.com/libsndfile/libsamplerate/releases/download/0.2.2/libsamplerate-0.2.2.tar.xz||-DBUILD_TESTING=OFF
fftw|3.3.10|autotools|audio|required|https://www.fftw.org/fftw-3.3.10.tar.gz||--disable-fortran --enable-shared --disable-static
taglib|1.13.1|cmake|audio|required|https://github.com/taglib/taglib/releases/download/v1.13.1/taglib-1.13.1.tar.gz||-DBUILD_TESTING=OFF -DBUILD_EXAMPLES=OFF
libarchive|3.7.7|cmake|audio|required|https://github.com/libarchive/libarchive/releases/download/v3.7.7/libarchive-3.7.7.tar.xz||-DENABLE_TEST=OFF -DENABLE_OPENSSL=OFF
curl|8.10.1|cmake|audio|required|https://curl.se/download/curl-8.10.1.tar.xz||-DCURL_USE_SCHANNEL=ON -DCURL_DISABLE_LDAP=ON -DUSE_NGHTTP2=OFF -DBUILD_TESTING=OFF -DBUILD_EXAMPLES=OFF
liblo|0.32|cmake|audio|required|https://github.com/radarsat1/liblo/releases/download/0.32/liblo-0.32.tar.gz||-DBUILD_TESTING=OFF
# -- plugins: LV2/Vamp/Aubio/resampling --------------------------------
vamp-plugin-sdk|2.10|custom|plugins|required|https://code.soundsoftware.ac.uk/attachments/download/2919/vamp-plugin-sdk-2.10.tar.gz||
rubberband|3.3.0|meson|plugins|required|https://github.com/breakfastquay/rubberband/archive/refs/tags/v3.3.0.tar.gz||-Dfftw=yes -Dresampler=libsamplerate -Dladspa=disabled -Dvamp=disabled -Dstatic=disabled -Dcmdline=disabled -Dtests=disabled
serd|0.32.2|meson|plugins|required|https://download.drobilla.net/serd-0.32.2.tar.xz||-Dtests=disabled -Dtools=disabled -Ddocs=disabled
sord|0.16.16|meson|plugins|required|https://download.drobilla.net/sord-0.16.16.tar.xz||-Dtests=disabled -Dtools=disabled -Ddocs=disabled
sratom|0.6.16|meson|plugins|required|https://download.drobilla.net/sratom-0.6.16.tar.xz||-Dtests=disabled -Ddocs=disabled
lilv|0.26.0|meson|plugins|required|https://download.drobilla.net/lilv-0.26.0.tar.xz||-Dtests=disabled -Dtools=disabled -Dbindings_py=disabled -Ddocs=disabled
lv2|1.18.10|meson|plugins|required|https://download.drobilla.net/lv2-1.18.10.tar.xz||-Dplugins=disabled -Dtests=disabled -Ddocs=disabled
portaudio|v190700_20210406|cmake|plugins|required|https://files.portaudio.com/archives/pa_stable_v190700_20210406.tgz||-DPA_BUILD_SHARED=ON -DPA_BUILD_STATIC=OFF -DPA_USE_WASAPI=ON -DPA_USE_DS=OFF -DPA_USE_WDMKS=OFF -DPA_USE_JACK=OFF -DPA_USE_ASIO=OFF
# -- optional: only when named explicitly ------------------------------
aubio|0.4.9|waf|plugins|optional|https://aubio.org/pub/aubio-0.4.9.tar.bz2||--disable-docs
libusb|1.0.27|autotools|plugins|optional|https://github.com/libusb/libusb/releases/download/v1.0.27/libusb-1.0.27.tar.bz2||--disable-udev --disable-tests-build
libwebsockets|4.3.3|cmake|plugins|optional|https://github.com/warmcat/libwebsockets/archive/refs/tags/v4.3.3.tar.gz||-DLWS_WITH_SSL=OFF -DLWS_WITHOUT_TESTAPPS=ON -DLWS_WITH_STATIC=OFF -DLWS_WITH_MINIMAL_EXAMPLES=OFF
drmingw|0.9.9|cmake|plugins|optional|https://github.com/jrfonseca/drmingw/releases/download/0.9.9/drmingw-0.9.9.tar.xz||
TABLE
}

# ---------------------------------------------------------------------------
# arguments
# ---------------------------------------------------------------------------
MODE=plan
ALLOW_UNPINNED=0
CONFIRM_ALL=0
TARGETS=()

while [ $# -gt 0 ]; do
	case "$1" in
		--plan) MODE=plan ;;
		--list) MODE=list ;;
		--fetch) MODE=fetch ;;
		--build) MODE=build ;;
		--all) MODE=all ;;
		--allow-unpinned) ALLOW_UNPINNED=1 ;;
		--confirm-all) CONFIRM_ALL=1 ;;
		-j|--jobs)
			[ $# -ge 2 ] || cross_die "$1 needs a value"
			CROSS_JOBS=$2
			shift
			;;
		-h|--help) usage; exit 0 ;;
		-*) cross_die "unknown option: $1 (see --help)" ;;
		*) TARGETS+=("$1") ;;
	esac
	shift
done

export CROSS_JOBS

if [ -z "${CROSS_TRIPLET:-}" ]; then
	cross_die "cross-env.sh did not set up the environment"
fi

# ---------------------------------------------------------------------------
# table helpers
# ---------------------------------------------------------------------------
rows() {
	libraries | while IFS= read -r line; do
		case "$line" in
			''|'#'*) continue ;;
		esac
		printf '%s\n' "$line"
	done
}

lookup() {
	local want=$1
	rows | while IFS='|' read -r name version bs stage kind url sha args; do
		if [ "$name" = "$want" ]; then
			printf '%s|%s|%s|%s|%s|%s\n' "$version" "$bs" "$kind" "$url" "$sha" "$args"
			return 0
		fi
	done
}

# ---------------------------------------------------------------------------
# output modes
# ---------------------------------------------------------------------------
print_plan() {
	local idx=0
	printf '%-3s %-9s %-16s %-18s %-10s %s\n' '#' 'stage' 'library' 'version' 'build' 'kind'
	rows | while IFS='|' read -r name version bs stage kind url sha args; do
		idx=$((idx + 1))
		printf '%-3s %-9s %-16s %-18s %-10s %s\n' "$idx" "$stage" "$name" "$version" "$bs" "$kind"
	done
	printf '\ntarget stack: %s\nsources: %s\nbuilds: %s\n' \
		"$WIN_STACK_PREFIX" "$CROSS_SRC" "$CROSS_BUILD"
}

print_list() {
	rows | while IFS='|' read -r name version bs stage kind url sha args; do
		printf '%-16s %-18s %s\n' "$name" "$version" "$url"
	done
}

# ---------------------------------------------------------------------------
# source handling
# ---------------------------------------------------------------------------
tarball_for() {
	local name=$1 version=$2 url=$3 ext
	ext=${url##*.}
	printf '%s/%s-%s.tar.%s' "$CROSS_SRC" "$name" "$version" "$ext"
}

fetch_one() {
	local name=$1 version=$2 url=$3 sha=$4 tarball
	tarball=$(tarball_for "$name" "$version" "$url")

	if [ ! -s "$tarball" ]; then
		mkdir -p "$CROSS_SRC"
		printf 'fetch: %s %s\n' "$name" "$version" >&2
		curl -fL --retry 3 --retry-delay 2 -o "$tarball.part" "$url"
		mv "$tarball.part" "$tarball"
	fi

	if [ -n "$sha" ]; then
		printf '%s  %s\n' "$sha" "$tarball" | sha256sum --check --status - \
			|| cross_die "checksum mismatch for $name ($tarball)"
	elif [ "$ALLOW_UNPINNED" != 1 ]; then
		cross_die "no SHA256 pinned for $name; fill the table or pass --allow-unpinned"
	else
		cross_warn "unpinned source: $name"
	fi

	printf '%s' "$tarball"
}

src_dir_for() {
	printf '%s/src/%s' "$CROSS_BUILD" "$1"
}

prepare_source() {
	local name=$1 tarball=$2 dir
	dir=$(src_dir_for "$name")

	if [ -f "$dir/.prepared" ]; then
		printf '%s' "$dir"
		return 0
	fi

	rm -rf "$dir"
	mkdir -p "$dir"
	# strips the top-level directory, so every source tree has the same layout
	tar -xf "$tarball" -C "$dir" --strip-components=1
	: >"$dir/.prepared"
	printf '%s' "$dir"
}

# ---------------------------------------------------------------------------
# build systems
# ---------------------------------------------------------------------------
split_args() {
	local raw=$1
	EXTRA_ARGS=()
	if [ -n "$raw" ]; then
		read -r -a EXTRA_ARGS <<<"$raw"
	fi
}

write_meson_cross_file() {
	mkdir -p "$CROSS_BUILD"
	cat >"$CROSS_MESON_FILE" <<EOF
# generated by tools/x-win/stack-build.sh - do not edit
[binaries]
c = '$(command -v "$CC" || printf '%s' "$CC")'
cpp = '$(command -v "$CXX" || printf '%s' "$CXX")'
ar = '$AR'
strip = '$STRIP'
windres = '$WINRC'

[properties]
# set exe_wrapper to a wine launcher only if a build really needs to run
# target binaries; leaving it unset keeps the build honest (AGENTS.md B5)
needs_exe_wrapper = true

[host_machine]
system = 'windows'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
EOF
}

build_autotools() {
	local raw=$1
	split_args "$raw"

	if [ ! -x ./configure ]; then
		[ -x ./autogen.sh ] || cross_die "no ./configure and no ./autogen.sh in $(pwd)"
		NOCONFIGURE=1 ./autogen.sh
	fi

	./configure --host="$CROSS_TRIPLET" \
		--prefix="$WIN_STACK_PREFIX" \
		--enable-shared --disable-static \
		"${EXTRA_ARGS[@]}"
	make -j"$CROSS_JOBS"
	make install
}

build_meson() {
	local raw=$1
	split_args "$raw"

	rm -rf _crossbuild
	meson setup _crossbuild \
		--cross-file "$CROSS_MESON_FILE" \
		--prefix "$WIN_STACK_PREFIX" \
		--libdir lib \
		--buildtype release \
		"${EXTRA_ARGS[@]}"
	ninja -C _crossbuild
	ninja -C _crossbuild install
}

build_cmake() {
	local raw=$1
	split_args "$raw"

	rm -rf _crossbuild
	cmake -S . -B _crossbuild \
		-DCMAKE_SYSTEM_NAME=Windows \
		-DCMAKE_C_COMPILER="$CC" \
		-DCMAKE_CXX_COMPILER="$CXX" \
		-DCMAKE_RC_COMPILER="$WINRC" \
		-DCMAKE_FIND_ROOT_PATH="$WIN_STACK_PREFIX" \
		-DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY \
		-DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY \
		-DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY \
		-DCMAKE_INSTALL_PREFIX="$WIN_STACK_PREFIX" \
		-DCMAKE_BUILD_TYPE=Release \
		"${EXTRA_ARGS[@]}"
	cmake --build _crossbuild -j "$CROSS_JOBS"
	cmake --install _crossbuild
}

build_waf() {
	local raw=$1
	split_args "$raw"

	./waf configure --prefix="$WIN_STACK_PREFIX" "${EXTRA_ARGS[@]}"
	./waf build -j"$CROSS_JOBS"
	./waf install
}

# boost is only used for its headers by Ardour; build the few libraries that
# legacy code may reference, controlled by BOOST_WITH.
build_boost() {
	local -a with=(--with-system)

	if [ -n "${BOOST_WITH:-}" ]; then
		read -r -a with <<<"$BOOST_WITH"
	fi

	./bootstrap.sh --prefix="$WIN_STACK_PREFIX" --with-toolset=gcc
	cat >"$CROSS_BUILD/boost-user-config.jam" <<EOF
using gcc : mingw : $CXX : <rc>$WINRC ;
EOF
	./b2 -j"$CROSS_JOBS" \
		--user-config="$CROSS_BUILD/boost-user-config.jam" \
		--layout=system --prefix="$WIN_STACK_PREFIX" \
		--without-python \
		target-os=windows threading=multi link=shared runtime-link=shared \
		toolset=gcc "${with[@]}" install
}

# vamp-plugin-sdk has no CMake/meson build; its Makefile.mingw expects the
# toolchain in the environment. Verify the variables on the first real run.
build_vamp_sdk() {
	[ -f Makefile.mingw ] \
		|| cross_die "vamp-plugin-sdk: no Makefile.mingw here; add a recipe (NOTES.md)"

	make -f Makefile.mingw -j"$CROSS_JOBS" install \
		CC="$CC" CXX="$CXX" AR="$AR" RANLIB="$RANLIB" \
		PREFIX="$WIN_STACK_PREFIX"
}

run_buildsystem() {
	local name=$1 bs=$2 raw=$3

	case "$bs" in
		autotools) build_autotools "$raw" ;;
		meson) build_meson "$raw" ;;
		cmake) build_cmake "$raw" ;;
		waf) build_waf "$raw" ;;
		custom)
			case "$name" in
				boost) build_boost ;;
				vamp-plugin-sdk) build_vamp_sdk ;;
				*) cross_die "no custom recipe for $name" ;;
			esac
			;;
		*) cross_die "unknown build system '$bs' for $name" ;;
	esac
}

# ---------------------------------------------------------------------------
# one library, end to end
# ---------------------------------------------------------------------------
build_row() {
	local name=$1 version=$2 bs=$3 url=$4 sha=$5 raw=$6
	local tarball dir log

	tarball=$(fetch_one "$name" "$version" "$url" "$sha")
	dir=$(prepare_source "$name" "$tarball")
	log="$CROSS_LOG/$name-$version.log"

	mkdir -p "$CROSS_LOG"
	write_meson_cross_file

	printf 'build: %s %s (%s)\n' "$name" "$version" "$bs"
	if ! ( cd "$dir" && run_buildsystem "$name" "$bs" "$raw" ) >>"$log" 2>&1; then
		printf '\n--- last lines of %s ---\n' "$log" >&2
		tail -n 25 "$log" >&2
		cross_die "building $name $version failed"
	fi
}

build_named() {
	local want=$1 row version bs kind url sha raw
	row=$(lookup "$want")
	if [ -z "$row" ]; then
		cross_die "unknown library: $want (see --list)"
	fi
	IFS='|' read -r version bs kind url sha raw <<<"$row"
	build_row "$want" "$version" "$bs" "$url" "$sha" "$raw"
}

build_all() {
	local name version bs stage kind url sha raw
	rows | while IFS='|' read -r name version bs stage kind url sha raw; do
		[ "$kind" = required ] || continue
		printf '%s\n' "$name|$version|$bs|$url|$sha|$raw"
	done >"$CROSS_BUILD/plan-required.txt"

	while IFS='|' read -r name version bs url sha raw; do
		build_row "$name" "$version" "$bs" "$url" "$sha" "$raw"
	done <"$CROSS_BUILD/plan-required.txt"
}

# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------
mkdir -p "$CROSS_SRC" "$CROSS_BUILD" "$CROSS_LOG"

case "$MODE" in
	plan)
		print_plan
		;;
	list)
		print_list
		;;
	fetch)
		while IFS='|' read -r name version bs stage kind url sha raw; do
			fetch_one "$name" "$version" "$url" "$sha" >/dev/null
		done < <(rows)
		printf 'sources fetched into %s\n' "$CROSS_SRC"
		;;
	build)
		[ ${#TARGETS[@]} -gt 0 ] || cross_die "--build needs at least one library name"
		for target in "${TARGETS[@]}"; do
			build_named "$target"
		done
		;;
	all)
		if [ "$CONFIRM_ALL" != 1 ]; then
			cross_die "--all builds the whole stack; pass --confirm-all if that is intended"
		fi
		build_all
		printf 'stack built into %s\n' "$WIN_STACK_PREFIX"
		;;
esac
