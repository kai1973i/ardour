#!/usr/bin/env bash
#
# stack-build.sh - build the dependency stack for the MSYS2-free
# Linux -> Windows x86_64 cross build of Ardour.
#
# This is scaffolding: it pins the library order, sources and build recipes so
# the work is reproducible. Versions, URLs and checksums were verified against
# upstream on 2026-12-03 (NOTES.md, "Pin-Pruefung"); no build has been run yet.
# Expect to adjust configure/meson arguments while walking through the
# milestones in PLAN.md.
#
#   tools/x-win/stack-build.sh                 # --plan: print the pinned order
#   tools/x-win/stack-build.sh --list          # names, versions and sources
#   tools/x-win/stack-build.sh --fetch         # download and checksum sources
#   tools/x-win/stack-build.sh --check-options # verify -D/-- args, run after
#                                              # every pin change
#   tools/x-win/stack-build.sh --print-table   # raw table for check-options.py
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
usage: stack-build.sh [--plan|--list|--fetch|--check-options|--print-table|
                       --build NAME...|--all] [OPTIONS]

  --plan            print the pinned build order (default)
  --list            print library names, versions and source URLs
  --fetch           download sources and verify checksums
  --check-options   verify every -D/-- argument against the build files of
                    the pinned sources; meson and waf refuse unknown options,
                    so those findings are errors, cmake/autotools are hints
  --print-table     print the raw pipe-separated pin table, the input of
                    check-options.py
  --build NAME...   fetch and build the named libraries
  --all             fetch and build every required library

  --allow-unpinned  continue although a pin has no SHA256 yet
  --confirm-all     required together with --all
  --strict          with --check-options: hints and missing sources fail too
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
# Pins were checked against the upstream releases on 2026-12-03 and the
# sha256 column holds the checksum of the archive as fetched. Keep both in the
# same commit when bumping a pin (CONTRIBUTING.md).
# ---------------------------------------------------------------------------
libraries() {
	cat <<'TABLE'
# -- base: C runtime support and GLib -------------------------------------
zlib|1.3.1|cmake|base|required|https://zlib.net/fossils/zlib-1.3.1.tar.gz|9a93b2b7dfdac77ceba5a558a580e74667dd6fede4585b91eefb60f03b72df23|-DZLIB_BUILD_EXAMPLES=OFF
libffi|3.4.6|autotools|base|required|https://github.com/libffi/libffi/releases/download/v3.4.6/libffi-3.4.6.tar.gz|b0dea9df23c863a7a50e825440f3ebffabd65df1497108e5d437747843895a4e|
pcre2|10.44|cmake|base|required|https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.44/pcre2-10.44.tar.bz2|d34f02e113cf7193a1ebf2770d3ac527088d485d4e047ed10e5d217c6ef5de96|-DPCRE2_BUILD_PCRE2_16=OFF -DPCRE2_BUILD_PCRE2_32=OFF -DPCRE2_SUPPORT_JIT=ON -DPCRE2_BUILD_TESTS=OFF
libiconv|1.17|autotools|base|required|https://ftpmirror.gnu.org/libiconv/libiconv-1.17.tar.gz|8f74213b56238c85a50a5329f77e06198771e70dd9a739779f4c02f65d971313|
gettext|0.22.5|autotools|base|required|https://ftpmirror.gnu.org/gettext/gettext-0.22.5.tar.gz|ec1705b1e969b83a9f073144ec806151db88127f5e40fe5a94cb6c8fa48996a0|--disable-java --disable-csharp --disable-rpath --without-emacs
expat|2.6.3|cmake|base|required|https://github.com/libexpat/libexpat/releases/download/R_2_6_3/expat-2.6.3.tar.gz|17aa6cfc5c4c219c09287abfc10bc13f0c06f30bb654b28bfe6f567ca646eb79|-DEXPAT_BUILD_EXAMPLES=OFF -DEXPAT_BUILD_TESTS=OFF -DEXPAT_BUILD_TOOLS=OFF
libxml2|2.13.4|autotools|base|required|https://download.gnome.org/sources/libxml2/2.13/libxml2-2.13.4.tar.xz|65d042e1c8010243e617efb02afda20b85c2160acdbfbcb5b26b80cec6515650|--without-python --without-lzma
glib|2.80.4|meson|base|required|https://download.gnome.org/sources/glib/2.80/glib-2.80.4.tar.xz|24e029c5dfc9b44e4573697adf33078a9827c48938555004b3b9096fa4ea034f|-Dtests=false -Dinstalled_tests=false -Ddocumentation=false -Dman=false -Dselinux=disabled -Dlibmount=disabled
# -- graphics: what ytk/ydk/ydk-pixbuf need -------------------------------
libpng|1.6.43|cmake|graphics|required|https://download.sourceforge.net/libpng/libpng-1.6.43.tar.gz|e804e465d4b109b5ad285a8fb71f0dd3f74f0068f91ce3cdfde618180c174925|-DPNG_SHARED=ON -DPNG_STATIC=OFF -DPNG_TESTS=OFF
libjpeg-turbo|3.0.3|cmake|graphics|required|https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.0.3/libjpeg-turbo-3.0.3.tar.gz|343e789069fc7afbcdfe44dbba7dbbf45afa98a15150e079a38e60e44578865d|-DENABLE_SHARED=ON -DENABLE_STATIC=OFF -DWITH_SIMD=OFF
freetype|2.13.3|cmake|graphics|required|https://download.savannah.gnu.org/releases/freetype/freetype-2.13.3.tar.xz|0550350666d427c74daeb85d5ac7bb353acba5f76956395995311a9c6f063289|-DBUILD_SHARED_LIBS=ON -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_BROTLI=ON
harfbuzz|9.0.0|meson|graphics|required|https://github.com/harfbuzz/harfbuzz/releases/download/9.0.0/harfbuzz-9.0.0.tar.xz|a41b272ceeb920c57263ec851604542d9ec85ee3030506d94662067c7b6ab89e|-Dtests=disabled -Ddocs=disabled -Dutilities=disabled -Dicu=disabled
fribidi|1.0.15|meson|graphics|required|https://github.com/fribidi/fribidi/releases/download/v1.0.15/fribidi-1.0.15.tar.xz|0bbc7ff633bfa208ae32d7e369cf5a7d20d5d2557a0b067c9aa98bcbf9967587|-Ddocs=false -Dbin=false -Dtests=false
fontconfig|2.15.0|meson|graphics|required|https://distfiles.macports.org/fontconfig/fontconfig-2.15.0.tar.xz|63a0658d0e06e0fa886106452b58ef04f21f58202ea02a94c39de0d3335d7c0e|-Dtests=disabled -Dtools=disabled
pixman|0.43.4|meson|graphics|required|https://cairographics.org/releases/pixman-0.43.4.tar.gz|a0624db90180c7ddb79fc7a9151093dc37c646d8c38d3f232f767cf64b85a226|-Dtests=disabled -Ddemos=disabled
cairo|1.18.0|meson|graphics|required|https://cairographics.org/releases/cairo-1.18.0.tar.xz|243a0736b978a33dee29f9cca7521733b78a65b5418206fef7bd1c3d4cf10b64|-Dxlib=disabled -Dxcb=disabled -Dtests=disabled
pango|1.54.0|meson|graphics|required|https://download.gnome.org/sources/pango/1.54/pango-1.54.0.tar.xz|8a9eed75021ee734d7fc0fdf3a65c3bba51dfefe4ae51a9b414a60c70b2d1ed8|-Dintrospection=disabled -Dbuild-testsuite=false -Dbuild-examples=false -Dfontconfig=enabled
# -- bindings: C++ layer used by Ardour's ytkmm/ydkmm --------------------
libsigc++|2.12.1|meson|bindings|required|https://download.gnome.org/sources/libsigc++/2.12/libsigc++-2.12.1.tar.xz|a9dbee323351d109b7aee074a9cb89ca3e7bcf8ad8edef1851f4cf359bd50843|-Dbuild-examples=false -Dbuild-tests=false -Dmaintainer-mode=false
glibmm|2.66.5|meson|bindings|required|https://download.gnome.org/sources/glibmm/2.66/glibmm-2.66.5.tar.xz|7b384662dd6ec3b86c0570331d32af05db2bd99a791602b767b4a0b2566ec149|-Dbuild-examples=false -Dbuild-documentation=false
cairomm|1.14.5|meson|bindings|required|https://cairographics.org/releases/cairomm-1.14.5.tar.xz|70136203540c884e89ce1c9edfb6369b9953937f6cd596d97c78c9758a5d48db|-Dbuild-examples=false -Dbuild-tests=false -Dbuild-documentation=false
pangomm|2.46.4|meson|bindings|required|https://download.gnome.org/sources/pangomm/2.46/pangomm-2.46.4.tar.xz|b92016661526424de4b9377f1512f59781f41fb16c9c0267d6133ba1cd68db22|-Dbuild-documentation=false
boost|1.86.0|custom|bindings|required|https://archives.boost.io/release/1.86.0/source/boost_1_86_0.tar.bz2|1bed88e40401b2cb7a1f76d4bab499e352fa4d0c5f31c0dbae64e24d34d7513b|
# -- audio: I/O and file formats ------------------------------------------
# libogg installs libogg.dll although its own import library records "ogg.dll"
# as the module to load; see post_install below, which ships that name too.
libogg|1.3.5|cmake|audio|required|https://downloads.xiph.org/releases/ogg/libogg-1.3.5.tar.xz|c4d91be36fc8e54deae7575241e03f4211eb102afb3fc0775fbbc1b740016705|-DINSTALL_DOCS=OFF -DBUILD_SHARED_LIBS=ON
libvorbis|1.3.7|autotools|audio|required|https://downloads.xiph.org/releases/vorbis/libvorbis-1.3.7.tar.xz|b33cc4934322bcbf6efcbacf49e3ca01aadbea4114ec9589d1b1e9d20f72954b|
flac|1.4.3|cmake|audio|required|https://downloads.xiph.org/releases/flac/flac-1.4.3.tar.xz|6c58e69cd22348f441b861092b825e591d0b822e106de6eb0ee4d05d27205b70|-DBUILD_TESTING=OFF -DBUILD_PROGRAMS=OFF -DBUILD_EXAMPLES=OFF -DWITH_OGG=ON -DBUILD_SHARED_LIBS=ON
opus|1.4|autotools|audio|required|https://downloads.xiph.org/releases/opus/opus-1.4.tar.gz|c9b32b4253be5ae63d1ff16eea06b94b5f0f2951b7a02aceef58e3a3ce49c51f|--disable-doc --disable-extra-programs
libsndfile|1.2.2|cmake|audio|required|https://github.com/libsndfile/libsndfile/releases/download/1.2.2/libsndfile-1.2.2.tar.xz|3799ca9924d3125038880367bf1468e53a1b7e3686a934f098b7e1d286cdb80e|-DBUILD_PROGRAMS=OFF -DBUILD_EXAMPLES=OFF -DBUILD_TESTING=OFF -DBUILD_SHARED_LIBS=ON
libsamplerate|0.2.2|cmake|audio|required|https://github.com/libsndfile/libsamplerate/releases/download/0.2.2/libsamplerate-0.2.2.tar.xz|3258da280511d24b49d6b08615bbe824d0cacc9842b0e4caf11c52cf2b043893|-DLIBSAMPLERATE_EXAMPLES=OFF -DBUILD_SHARED_LIBS=ON
fftw|3.3.10|autotools|audio|required|https://www.fftw.org/fftw-3.3.10.tar.gz|56c932549852cddcfafdab3820b0200c7742675be92179e59e6215b340e26467|--disable-fortran --disable-shared --enable-static --enable-threads
fftwf|3.3.10|autotools|audio|required|https://www.fftw.org/fftw-3.3.10.tar.gz|56c932549852cddcfafdab3820b0200c7742675be92179e59e6215b340e26467|--disable-fortran --disable-shared --enable-static --enable-float --enable-threads
taglib|1.13.1|cmake|audio|required|https://github.com/taglib/taglib/releases/download/v1.13.1/taglib-1.13.1.tar.gz|c8da2b10f1bfec2cd7dbfcd33f4a2338db0765d851a50583d410bacf055cfd0b|-DBUILD_TESTING=OFF -DBUILD_EXAMPLES=OFF -DBUILD_SHARED_LIBS=ON
libarchive|3.7.7|cmake|audio|required|https://github.com/libarchive/libarchive/releases/download/v3.7.7/libarchive-3.7.7.tar.xz|879acd83c3399c7caaee73fe5f7418e06087ab2aaf40af3e99b9e29beb29faee|-DENABLE_TEST=OFF -DENABLE_OPENSSL=OFF -DBUILD_SHARED_LIBS=ON
curl|8.10.1|cmake|audio|required|https://curl.se/download/curl-8.10.1.tar.xz|73a4b0e99596a09fa5924a4fb7e4b995a85fda0d18a2c02ab9cf134bebce04ee|-DCURL_USE_SCHANNEL=ON -DCURL_DISABLE_LDAP=ON -DUSE_NGHTTP2=OFF -DBUILD_TESTING=OFF -DBUILD_EXAMPLES=OFF -DBUILD_SHARED_LIBS=ON
# liblo's configure appends "-Werror -DWIN32 -D_WIN32_WINNT=0x501" for every
# Windows target, and its win32 code paths trip unused-variable warnings there.
# Not treating warnings as errors for this one library keeps the build honest
# otherwise (a real error still stops it).
liblo|0.32|autotools|audio|required|https://github.com/radarsat1/liblo/releases/download/0.32/liblo-0.32.tar.gz|5df05f2a0395fc5ac90f6b538b8c82bb21941406fd1a70a765c7336a47d70208|--disable-tests --disable-network-tests --disable-tools --disable-examples CFLAGS="-O2 -mstackrealign -Wno-error"
# pango's fontconfig backend is off by default when the target system is
# windows (meson thinks fontconfig is unavailable there), and without it pango
# skips pangoft2 entirely - gtk2_ardour/bundle_env_mingw.cc includes
# pango/pangoft2.h and links PANGOFT2.  Our fontconfig is in the cross prefix.
# fftw is built statically: its threads library is a thin layer on top of the
# main library and reaches into internals that the DLL export list hides, so a
# shared threads library cannot be linked ("undefined reference to
# fftw_mksolver"; libtool refuses the DLL outright without -no-undefined).
# Ardour needs that library: libs/ardour/globals.cc calls
# fftwf_make_planner_thread_safe().
# -- plugins: LV2/Vamp/Aubio/resampling --------------------------------
vamp-plugin-sdk|2.10|custom|plugins|required|https://github.com/vamp-plugins/vamp-plugin-sdk/archive/refs/tags/vamp-plugin-sdk-v2.10.tar.gz|b552bc91817294c7f90ea07d70938642ebf15d5e3bafc81cf7d55efab9995399|
rubberband|3.3.0|meson|plugins|required|https://github.com/breakfastquay/rubberband/archive/refs/tags/v3.3.0.tar.gz|2bb837fe00932442ca90e185af8a468f7591df0c002b4a9e27a1bced1563ac84|-Dfft=fftw -Dresampler=libsamplerate -Dladspa=disabled -Dvamp=disabled -Dcmdline=disabled -Dtests=disabled -Dlv2=disabled -Djni=disabled
serd|0.32.6|meson|plugins|required|https://download.drobilla.net/serd-0.32.6.tar.xz|0fbe094952fe176ba4da4f2f767ddfb5f60e67e64d1761b4383a0b872cfd071a|-Dtests=disabled -Dtools=disabled -Ddocs=disabled
zix|0.8.2|meson|plugins|required|https://download.drobilla.net/zix-0.8.2.tar.xz|4c73aab0f8cbbfe56b00c8c6d648316021e699c5ae6cbf254391ef309047e67b|-Dtests=disabled -Dtests_cpp=disabled -Ddocs=disabled -Dposix=disabled
sord|0.16.22|meson|plugins|required|https://download.drobilla.net/sord-0.16.22.tar.xz|bb23b34b216579136795d518cffa73d91cf205594ce9accebfd408afb839173f|-Dtests=disabled -Dtools=disabled -Ddocs=disabled
lv2|1.18.10|meson|plugins|required|https://github.com/lv2/lv2/archive/refs/tags/v1.18.10.tar.gz|250a9a213551795f7f11ea44ae1013a1a9ee2dbb910dc2616a954797bd0e272f|-Dplugins=disabled -Dtests=disabled -Ddocs=disabled
sratom|0.6.16|meson|plugins|required|https://download.drobilla.net/sratom-0.6.16.tar.xz|71c157991183e53d0555393bb4271c75c9b5f5dab74a5ef22f208bb22de322c4|-Dtests=disabled -Ddocs=disabled
lilv|0.26.0|meson|plugins|required|https://download.drobilla.net/lilv-0.26.0.tar.xz|912f9d025a6b5d96244d8dc51e75dbfc6793e39876b53c196dba1662308db7f0|-Dtests=disabled -Dtools=disabled -Dbindings_py=disabled -Dbindings_cpp=disabled -Ddocs=disabled -Dhtml=disabled -Dsinglehtml=disabled
portaudio|v190700_20210406|cmake|plugins|required|https://files.portaudio.com/archives/pa_stable_v190700_20210406.tgz|47efbf42c77c19a05d22e627d42873e991ec0c1357219c0d74ce6a2948cb2def|-DPA_BUILD_SHARED=ON -DPA_BUILD_STATIC=OFF -DPA_BUILD_TESTS=OFF -DPA_BUILD_EXAMPLES=OFF -DPA_USE_WASAPI=ON -DPA_USE_DS=OFF -DPA_USE_WDMKS=OFF -DPA_USE_JACK=OFF -DPA_USE_ASIO=OFF
# -- optional: only when named explicitly ------------------------------
aubio|0.4.9|waf|plugins|required|https://aubio.org/pub/aubio-0.4.9.tar.bz2|d48282ae4dab83b3dc94c16cf011bcb63835c1c02b515490e1883049c3d1f3da|--disable-docs --disable-examples --disable-tests --with-target-platform=win64 --libdir=$WIN_STACK_PREFIX/lib --notests CFLAGS="$CFLAGS -Dstrerror_r(a,b,c)=strerror_s(b,c,a)"
libusb|1.0.27|autotools|plugins|optional|https://github.com/libusb/libusb/releases/download/v1.0.27/libusb-1.0.27.tar.bz2|ffaa41d741a8a3bee244ac8e54a72ea05bf2879663c098c82fc5757853441575|--disable-udev --disable-tests-build
libwebsockets|4.3.3|cmake|plugins|optional|https://github.com/warmcat/libwebsockets/archive/refs/tags/v4.3.3.tar.gz|6fd33527b410a37ebc91bb64ca51bdabab12b076bc99d153d7c5dd405e4bdf90|-DLWS_WITH_SSL=OFF -DLWS_WITHOUT_TESTAPPS=ON -DLWS_WITH_STATIC=OFF -DLWS_WITH_MINIMAL_EXAMPLES=OFF
# Dr. Mingw is fetched from git ("git+cmake") because its tarball has no
# submodules: libdwarf, zlib and libstdc++-free helpers live in
# thirdparty/<name>. The tag is pinned by the commit it names instead of by a
# tarball checksum.
#
# It also needs a win32-thread toolchain (its cmake stops with "Win32 threads
# required", because it does not want the libwinpthread dependency), so this one
# library is built with the win32 variant of the same gcc. Its C ABI exports are
# what Ardour links against, so the posix stack is unaffected.
drmingw|0.9.13|git+cmake|plugins|optional|https://github.com/jrfonseca/drmingw.git|5dc71ed07394ffc0abbc22bae3c38a8ba76fdc28|-DCMAKE_C_COMPILER=x86_64-w64-mingw32-gcc-win32 -DCMAKE_CXX_COMPILER=x86_64-w64-mingw32-g++-win32
TABLE
}

# ---------------------------------------------------------------------------
# arguments
# ---------------------------------------------------------------------------
MODE=plan
ALLOW_UNPINNED=0
CONFIRM_ALL=0
STRICT=0
TARGETS=()

while [ $# -gt 0 ]; do
	case "$1" in
		--plan) MODE=plan ;;
		--list) MODE=list ;;
		--fetch) MODE=fetch ;;
		--build) MODE=build ;;
		--all) MODE=all ;;
		--check-options) MODE=check-options ;;
		--print-table) MODE=print-table ;;
		--allow-unpinned) ALLOW_UNPINNED=1 ;;
		--confirm-all) CONFIRM_ALL=1 ;;
		--strict) STRICT=1 ;;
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
	# Read every row instead of returning early: leaving the loop would close
	# the pipe, `rows` would get SIGPIPE and pipefail turns that into a silent
	# exit 141 before anything is built.
	rows | while IFS='|' read -r name version bs stage kind url sha args; do
		[ "$name" = "$want" ] || continue
		printf '%s|%s|%s|%s|%s|%s\n' "$version" "$bs" "$kind" "$url" "$sha" "$args"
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
		curl -fL --retry 5 --retry-delay 3 --retry-connrefused \
			--connect-timeout 30 --max-time 1200 \
			-o "$tarball.part" "$url"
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

# A tarball cannot carry git submodules, so a row that needs them is cloned from
# its tag with --recurse-submodules and pinned by the commit that tag names. The
# checkout lives in the source cache; the build happens on a copy in
# $CROSS_BUILD, so object files never land in the cache.
prepare_git_source() {
	local name=$1 version=$2 url=$3 commit=$4 cached dir got

	command -v git >/dev/null 2>&1 || cross_die "$name needs git to fetch its sources"

	cached="$CROSS_SRC/git/$name-$version"
	if [ -d "$cached/.git" ] \
		&& [ "$(git -C "$cached" rev-parse HEAD 2>/dev/null)" = "$commit" ]; then
		:
	else
		mkdir -p "$CROSS_SRC/git"
		printf 'clone: %s %s\n' "$name" "$version" >&2
		rm -rf "$cached"
		git clone --quiet --depth 1 --branch "$version" \
			--recurse-submodules --shallow-submodules \
			"$url" "$cached" >&2 \
			|| cross_die "cloning $name $version failed"
		got=$(git -C "$cached" rev-parse HEAD)
		[ "$got" = "$commit" ] \
			|| cross_die "$name $version is $got, expected $commit"
	fi

	dir=$(src_dir_for "$name")
	rm -rf "$dir"
	mkdir -p "$dir"
	cp -a "$cached/." "$dir/"
	printf '%s' "$dir"
}

# ---------------------------------------------------------------------------
# build systems
# ---------------------------------------------------------------------------
split_args() {
	local raw=$1
	EXTRA_ARGS=()
	[ -n "$raw" ] || return 0
	# eval rather than read -a so a row can pass quoting-sensitive arguments,
	# e.g. CFLAGS="-O2 -Wno-error=unused-variable". The table is our own data.
	local -a parts=()
	eval "parts=($raw)"
	# NAME=value tokens are environment for the recipe, not configure options;
	# autotools reads them either way, waf and meson only from the environment.
	local part
	for part in "${parts[@]}"; do
		case $part in
		[A-Z_]*=*) export "${part?}" ;;
		*) EXTRA_ARGS+=("$part") ;;
		esac
	done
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
# Without this meson looks for a cross pkg-config called
# $CROSS_TRIPLET-pkg-config, does not find it, reports "pkg-config: NO" and
# then silently builds bundled copies of our dependencies from wrapdb.
pkg-config = '$(command -v pkg-config || printf 'pkg-config')'

[properties]
# set exe_wrapper to a wine launcher only if a build really needs to run
# target binaries; leaving it unset keeps the build honest (AGENTS.md B5)
needs_exe_wrapper = true
pkg_config_libdir = '$WIN_STACK_PREFIX/lib/pkgconfig:$WIN_STACK_PREFIX/share/pkgconfig'

[built-in options]
# Meson ignores CPPFLAGS/LDFLAGS from the environment in a cross build, so the
# prefix has to be named here: glib probes 'intl' with the compiler (header +
# -lintl), not with pkg-config, and fails on gettext's libintl otherwise.
# the toolchain has no libgcc/libstdc++ runtime DLLs, see cross-env.sh
c_args = ['-I$WIN_STACK_PREFIX/include']
cpp_args = ['-I$WIN_STACK_PREFIX/include']
c_link_args = ['-static-libgcc', '-static-libstdc++', '-Wl,--allow-multiple-definition', '-L$WIN_STACK_PREFIX/lib']
cpp_link_args = ['-static-libgcc', '-static-libstdc++', '-Wl,--allow-multiple-definition', '-L$WIN_STACK_PREFIX/lib']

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

	# NAME=value rows can add flags that only the build step may see: libtool's
	# -no-undefined, for example, is unknown to the compiler tests configure
	# runs, so passing it in LDFLAGS would break configure itself.
	local -a make_vars=()
	if [ -n "${CROSS_MAKE_LDFLAGS:-}" ]; then
		make_vars+=("LDFLAGS=$LDFLAGS $CROSS_MAKE_LDFLAGS")
	fi
	make -j"$CROSS_JOBS" "${make_vars[@]}"
	make install "${make_vars[@]}"
}

build_meson() {
	local raw=$1
	split_args "$raw"

	rm -rf _crossbuild
	# nofallback: a dependency that is not in our prefix must fail loudly
	# instead of being replaced by a wrapped copy of another version (B4/B8)
	meson setup _crossbuild \
		--cross-file "$CROSS_MESON_FILE" \
		--wrap-mode nofallback \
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
		-DCMAKE_SYSTEM_PROCESSOR="$XARCH" \
		-DCMAKE_C_COMPILER="$CC" \
		-DCMAKE_CXX_COMPILER="$CXX" \
		-DCMAKE_RC_COMPILER="$WINRC" \
		-DCMAKE_FIND_ROOT_PATH="$WIN_STACK_PREFIX" \
		-DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY \
		-DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY \
		-DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY \
		-DCMAKE_INSTALL_PREFIX="$WIN_STACK_PREFIX" \
		-DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_SHARED_LINKER_FLAGS="$RUNTIME_DLL_LINK_FLAGS" \
		-DCMAKE_MODULE_LINKER_FLAGS="$RUNTIME_DLL_LINK_FLAGS" \
		-DCMAKE_EXE_LINKER_FLAGS="$RUNTIME_LINK_FLAGS" \
		"${EXTRA_ARGS[@]}"
	cmake --build _crossbuild -j "$CROSS_JOBS"
	cmake --install _crossbuild
}

build_waf() {
	local raw=$1
	split_args "$raw"

	# Two helpers this build environment needs for waf projects:
	#
	#  * Some releases bundle a waf that predates Python 3.12: aubio 0.4.9
	#    carries waf 2.0.14, which imports the removed `imp` module and opens
	#    files in the removed 'rU' mode.  When the bundled waf cannot even
	#    start, the waf this repository carries builds the tree instead; its
	#    waflib has to replace the bundled one because the working directory
	#    shadows the module search path.
	#  * aubio's export generator shells out to plain `nm`/`python`.
	local waf=./waf
	if ! python3 ./waf --version >/dev/null 2>&1; then
		echo "cross-env: the bundled waf does not run here, using the repository's waf"
		waf="$(cd "$script_dir/../.." && pwd)/waf"
		rm -rf waflib
	fi

	local shim=$CROSS_BUILD/bin-shim
	mkdir -p "$shim"
	if [ ! -x "$shim/python" ]; then
		ln -sf "$(command -v python3)" "$shim/python"
	fi
	if [ ! -x "$shim/nm" ] && command -v x86_64-w64-mingw32-nm >/dev/null 2>&1; then
		ln -sf "$(command -v x86_64-w64-mingw32-nm)" "$shim/nm"
	fi
	export PATH="$shim:$PATH"

	"$waf" configure --prefix="$WIN_STACK_PREFIX" "${EXTRA_ARGS[@]}"

	# waf_unit_test runs the test binaries from the build step onwards, not at
	# configure time, so --notests has to go to every command.  A PE file
	# cannot run on this host anyway (B5).
	local -a build_args=(-j"$CROSS_JOBS")
	if grep -qs 'waf_unit_test' wscript; then
		build_args+=(--notests)
	fi
	"$waf" build "${build_args[@]}"
	"$waf" install "${build_args[@]}"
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
	# b2 refuses --without-python next to --with-<library>; the --with list is
	# what limits the build, so only that is passed.
	./b2 -j"$CROSS_JOBS" \
		--user-config="$CROSS_BUILD/boost-user-config.jam" \
		--layout=system --prefix="$WIN_STACK_PREFIX" \
		target-os=windows architecture=x86 address-model=64 variant=release \
		threading=multi link=shared runtime-link=shared \
		toolset=gcc "${with[@]}" install
}

# vamp-plugin-sdk has no CMake/meson build and its mingw makefile has no
# install target: build with build/Makefile.mingw64, then install headers,
# import libraries and DLLs by hand and generate the pkg-config files from
# pkgconfig/*.pc.in (placeholder %PREFIX%). The hostsdk .pc adds -ldl, which
# mingw does not have, so it is stripped here.
build_vamp_sdk() {
	local mk=build/Makefile.mingw64 pc

	[ -f "$mk" ] || cross_die "vamp-plugin-sdk: $mk missing in $(pwd)"

	# Only the SDK libraries: the default target also builds the simple host and
	# runs the test suite, which would try to execute a Windows binary here.
	# The Makefile links the DLLs with plain -shared, so it never writes the
	# import libraries Ardour links against; --out-implib asks the linker for
	# them.
	make -f "$mk" -j"$CROSS_JOBS" TOOLPREFIX="$CROSS_TRIPLET-" \
		SDK_DYNAMIC_LDFLAGS="-shared -Wl,-Bsymbolic -Wl,--out-implib,libvamp-sdk.dll.a" \
		HOSTSDK_DYNAMIC_LDFLAGS="-shared -Wl,-Bsymbolic -Wl,--out-implib,libvamp-hostsdk.dll.a" \
		sdk

	install -d "$WIN_STACK_PREFIX/include" \
	           "$WIN_STACK_PREFIX/lib/pkgconfig" \
	           "$WIN_STACK_PREFIX/bin"
	cp -R vamp vamp-sdk vamp-hostsdk "$WIN_STACK_PREFIX/include/"
	install -m 644 libvamp-sdk.dll.a libvamp-hostsdk.dll.a "$WIN_STACK_PREFIX/lib/"
	install -m 755 libvamp-sdk.dll libvamp-hostsdk.dll "$WIN_STACK_PREFIX/bin/"

	for pc in vamp vamp-sdk vamp-hostsdk; do
		sed -e "s|%PREFIX%|$WIN_STACK_PREFIX|g" -e 's| -ldl||' \
			"pkgconfig/$pc.pc.in" > "$WIN_STACK_PREFIX/lib/pkgconfig/$pc.pc"
	done
}

run_buildsystem() {
	local name=$1 bs=$2 raw=$3

	# gettext: the tools do not link here — gettext-tools/src/write-catalog.c
	# calls close() and gnulib turns that into a link-time trap
	# (close_used_without_requesting_gnulib_module_close); ac_cv_func_close
	# does not change it. The target side only needs libintl from
	# gettext-runtime, and target .exe tools cannot run on the build host
	# anyway (B5), so build just that subdirectory.
	if [ "$name" = gettext ]; then
		split_args "$raw"
		./configure --host="$CROSS_TRIPLET" \
			--prefix="$WIN_STACK_PREFIX" \
			--enable-shared --disable-static \
			"${EXTRA_ARGS[@]}"
		make -C gettext-runtime -j"$CROSS_JOBS"
		make -C gettext-runtime install
		return 0
	fi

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
	local buildsystem=${bs#git+}

	if [ "$buildsystem" != "$bs" ]; then
		dir=$(prepare_git_source "$name" "$version" "$url" "$sha")
	else
		tarball=$(fetch_one "$name" "$version" "$url" "$sha")
		dir=$(prepare_source "$name" "$tarball")
	fi
	log="$CROSS_LOG/$name-$version.log"

	mkdir -p "$CROSS_LOG"
	write_meson_cross_file

	printf 'build: %s %s (%s)\n' "$name" "$version" "$bs"
	if ! ( cd "$dir" && run_buildsystem "$name" "$buildsystem" "$raw" ) >>"$log" 2>&1; then
		printf '\n--- last lines of %s ---\n' "$log" >&2
		tail -n 25 "$log" >&2
		cross_die "building $name $version failed"
	fi

	post_install "$name" "$dir"
}

# Fix up what an upstream install step gets wrong for our stack. Kept per
# library so the table stays a plain data table.
post_install() {
	local name=$1 dir=${2:-} f

	case $name in
		libogg)
			# libogg's cmake target is called "ogg", but mingw's platform module
			# sets CMAKE_SHARED_LIBRARY_PREFIX to "lib" after any -D on the command
			# line, so the file was installed as libogg.dll while the import
			# library - and through it libFLAC, libvorbis and libsndfile - records
			# "ogg.dll" as the module to load.  Linking was fine, loading was not:
			# the Wine run of the built Ardour stopped with a missing ogg.dll.
			# Ship the name its own consumers ask for.
			if [ -f "$WIN_STACK_PREFIX/bin/libogg.dll" ]; then
				cp -a "$WIN_STACK_PREFIX/bin/libogg.dll" \
					"$WIN_STACK_PREFIX/bin/ogg.dll"
			fi
			;;
		zlib)
			# zlib's own zlib.pc.cmakein asks for -lz while the MinGW build
			# installs libzlib.dll.a; MSYS2 ships both names for this reason.
			for f in libzlib.dll.a libz.a libzlib.a; do
				[ -f "$WIN_STACK_PREFIX/lib/$f" ] && break
				f=""
			done
			[ -n "$f" ] || cross_die "zlib installed no library to link against"
			ln -sf "$f" "$WIN_STACK_PREFIX/lib/libz.dll.a"
			;;
		drmingw)
			# drmingw installs its DLLs as LIBRARY artifacts, which CMake
			# ignores on Windows (they are RUNTIME there), so nothing but the
			# header lands in the prefix. Ardour links -lexchndl -lmgwhelp,
			# so both DLLs and both import libraries are copied by hand.
			for f in "$dir/_crossbuild/bin/exchndl.dll" \
				"$dir/_crossbuild/bin/mgwhelp.dll"; do
				[ -f "$f" ] || cross_die "drmingw did not build $(basename "$f")"
				cp -a "$f" "$WIN_STACK_PREFIX/bin/"
			done
			for f in "$dir/_crossbuild/lib/libexchndl.dll.a" \
				"$dir/_crossbuild/lib/libmgwhelp.dll.a"; do
				[ -f "$f" ] || cross_die "drmingw did not build $(basename "$f")"
				cp -a "$f" "$WIN_STACK_PREFIX/lib/"
			done
			;;
	esac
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
# option check
#
# Hand the table to check-options.py, which compares every -D/-- argument with
# the build files of the pinned archive. Meson and waf reject unknown options,
# so those are errors; cmake and autotools only warn, so those are hints.
# Run it after every pin change, before a full build.
# ---------------------------------------------------------------------------
check_options() {
	local -a check_args

	command -v python3 >/dev/null 2>&1 \
		|| cross_die "--check-options needs python3"

	check_args=("$CROSS_SRC")
	[ "$STRICT" = 1 ] && check_args+=(--strict)

	rows | python3 "$script_dir/check-options.py" "${check_args[@]}"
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
			case "$bs" in
				git+*) prepare_git_source "$name" "$version" "$url" "$sha" >/dev/null ;;
				*) fetch_one "$name" "$version" "$url" "$sha" >/dev/null ;;
			esac
		done < <(rows)
		printf 'sources fetched into %s\n' "$CROSS_SRC"
		;;
	check-options)
		check_options
		;;
	print-table)
		rows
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
