#!/usr/bin/env bash
#
# cross-env.sh - environment for building Ardour for Windows x86_64 on Linux,
# without MSYS2. Sourced by tools/x-win/stack-build.sh and intended to be
# sourced by hand before running ./waf configure.
#
#   . tools/x-win/cross-env.sh     # set up the environment
#   tools/x-win/cross-env.sh       # print and verify it
#
# It only sets variables and checks the host; it never builds anything.
#
# Layout (override with environment variables):
#   WIN_STACK_PREFIX  target libraries for Windows   (default ~/win-stack-w64)
#   WIN_STACK_HOST    native generator tools (glib)  (default <prefix>-host)
#   CROSS_SRC         downloaded sources             (default ~/win-src)
#   CROSS_BUILD       build trees                    (default ~/win-build)
#   CROSS_LOG         per-library logs               (default ~/win-log)
#
# See AGENTS.md (B1-B4) for the rules this environment enforces.

if [ -n "${BASH_VERSION:-}" ]; then
	_cross_env_sourced=1
	[ "${BASH_SOURCE[0]}" = "$0" ] && _cross_env_sourced=0
else
	echo "cross-env.sh: bash is required" >&2
	exit 1
fi

cross_die() {
	printf 'cross-env: %s\n' "$*" >&2
	exit 1
}

cross_warn() {
	printf 'cross-env: warning: %s\n' "$*" >&2
}

# ---------------------------------------------------------------------------
# target
# ---------------------------------------------------------------------------

XARCH="${XARCH:-x86_64}"

case "$XARCH" in
	x86_64|amd64)
		XARCH=x86_64
		CROSS_TRIPLET=x86_64-w64-mingw32
		;;
	*)
		cross_die "only x86_64 is supported (AGENTS.md B2), got XARCH=$XARCH"
		;;
esac

# ---------------------------------------------------------------------------
# prefixes
# ---------------------------------------------------------------------------

WIN_STACK_PREFIX="${WIN_STACK_PREFIX:-$HOME/win-stack-w64}"
WIN_STACK_HOST="${WIN_STACK_HOST:-${WIN_STACK_PREFIX}-host}"
CROSS_SRC="${CROSS_SRC:-$HOME/win-src}"
CROSS_BUILD="${CROSS_BUILD:-$HOME/win-build}"
CROSS_LOG="${CROSS_LOG:-$HOME/win-log}"
CROSS_JOBS="${CROSS_JOBS:-$(nproc 2>/dev/null || echo 4)}"

export XARCH CROSS_TRIPLET
export WIN_STACK_PREFIX WIN_STACK_HOST
export CROSS_SRC CROSS_BUILD CROSS_LOG CROSS_JOBS

# ---------------------------------------------------------------------------
# toolchain
# ---------------------------------------------------------------------------

export CC="${CROSS_TRIPLET}-gcc"
export CXX="${CROSS_TRIPLET}-g++"
export CPP="${CROSS_TRIPLET}-cpp"
export AR="${CROSS_TRIPLET}-ar"
export LD="${CROSS_TRIPLET}-ld"
export NM="${CROSS_TRIPLET}-nm"
export AS="${CROSS_TRIPLET}-as"
export STRIP="${CROSS_TRIPLET}-strip"
export WINRC="${CROSS_TRIPLET}-windres"
export RANLIB="${CROSS_TRIPLET}-ranlib"
export DLLTOOL="${CROSS_TRIPLET}-dlltool"

# Ardour's wscript derives the SIMD feature set from this substring; keep it.
case "$CC" in
	*x86_64-w64*) ;;
	*) cross_die "CC (=$CC) must contain 'x86_64-w64', see wscript build_target checks" ;;
esac

export CFLAGS="${CFLAGS:-} -O2 -mstackrealign"
export CXXFLAGS="${CXXFLAGS:-} -O2 -mstackrealign"
export CPPFLAGS="${CPPFLAGS:-} -I$WIN_STACK_PREFIX/include"

# Ubuntu's mingw-w64 packages ship libwinpthread-1.dll but no libgcc or
# libstdc++ runtime DLL: any shared library that references them would need
# files the toolchain does not have. Link both statically instead; it is the
# documented deviation from AGENTS.md B3. Meson needs the same flags in its
# cross file, cmake on its linker command line (both set by stack-build.sh).
# -L$WIN_STACK_PREFIX/lib: some libraries link stack dependencies by bare name
# (-lz in taglib's cmake, for instance), which only works when the stack libdir
# is on the linker search path.
RUNTIME_LINK_FLAGS="-static-libgcc -static-libstdc++ -L$WIN_STACK_PREFIX/lib"
export RUNTIME_LINK_FLAGS
# A C++ shared library linked with -static-libgcc exports the unwind helpers it
# pulled from libgcc_eh.a, so the next C++ DLL that links libgcc statically sees
# two definitions of _Unwind_Resume and refuses to link. That is what stopped
# glibmm after libsigc++ was built. The duplicated unwind code is identical and
# lives inside each DLL, so allow the duplicate for DLL links; executables keep
# the strict flags.
RUNTIME_DLL_LINK_FLAGS="$RUNTIME_LINK_FLAGS -Wl,--allow-multiple-definition"
export RUNTIME_DLL_LINK_FLAGS
# --allow-multiple-definition: glibmm and sigc++ DLLs export _Unwind_Resume,
# which the static libgcc_eh also brings in, so every link that pulls in both
# reports a multiple definition.  The same flag is already part of
# RUNTIME_DLL_LINK_FLAGS for the stack itself.
export LDFLAGS="${LDFLAGS:-} -L$WIN_STACK_PREFIX/lib $RUNTIME_LINK_FLAGS -Wl,--allow-multiple-definition"

# ---------------------------------------------------------------------------
# pkg-config isolation (AGENTS.md B4)
# ---------------------------------------------------------------------------

unset PKG_CONFIG_PATH
unset PKG_CONFIG_SYSROOT_DIR
export PKG_CONFIG_LIBDIR="$WIN_STACK_PREFIX/lib/pkgconfig:$WIN_STACK_PREFIX/share/pkgconfig"
export PKG_CONFIG_ALLOW_SYSTEM_CFLAGS=0
export PKG_CONFIG_ALLOW_SYSTEM_LIBS=0

# ---------------------------------------------------------------------------
# PATH
# ---------------------------------------------------------------------------

export PATH="$WIN_STACK_PREFIX/bin:$WIN_STACK_HOST/bin:$PATH"

# ---------------------------------------------------------------------------
# flags reused by Ardour's configure (see tools/x-win/compile.sh)
# ---------------------------------------------------------------------------

ARDOUR_CONFIGURE_FLAGS="--keepflags --dist-target=mingw \
--also-include=$WIN_STACK_PREFIX/include --also-libdir=$WIN_STACK_PREFIX/lib \
--boost-include=$WIN_STACK_PREFIX/include \
--with-backends=portaudio,dummy \
--prefix=$WIN_STACK_PREFIX --libdir=$WIN_STACK_PREFIX/lib"

# Ardour calls fftwf_make_planner_thread_safe() from libs/ardour/globals.cc, but
# its wscripts add -lfftw3f_threads only for non-mingw targets, so the Ardour
# steps add it themselves.  It must not be part of LDFLAGS here: the stack is
# built before fftw exists.
ARDOUR_EXTRA_LIBS="-lfftw3f_threads"

export ARDOUR_CONFIGURE_FLAGS
export ARDOUR_EXTRA_LIBS

# ---------------------------------------------------------------------------
# checks
# ---------------------------------------------------------------------------

cross_check() {
	local missing=0 tool gcc_output

	case ":$PATH:" in
		*:/msys64/*|*:/ucrt64/*|*:/clang64/*)
			cross_warn "MSYS2 directories in PATH; this build path must be MSYS2-free (B1)"
			;;
	esac

	for tool in "$CC" "$CXX" "$AR" "$LD" "$NM" "$AS" "$STRIP" "$WINRC" \
	            "$RANLIB" "$DLLTOOL" pkg-config make; do
		command -v "$tool" >/dev/null 2>&1 || {
			cross_warn "missing tool: $tool"
			missing=1
		}
	done

	if command -v "$CC" >/dev/null 2>&1; then
		gcc_output=$("$CC" -v 2>&1 || true)
		case "$gcc_output" in
			*--enable-threads=posix*) ;;
			*) cross_warn "$CC is not a posix-threads build (AGENTS.md B2)" ;;
		esac
		case "$gcc_output" in
			*--enable-tls*) ;;
			*) cross_warn "$CC lacks --enable-tls; MINGW_NATIVE_TLS will stay undefined" ;;
		esac
	fi

	if command -v pkg-config >/dev/null 2>&1; then
		pkg-config --exists glib-2.0 \
			|| printf 'cross-env: glib-2.0 not in %s (stack not built yet)\n' \
			          "$WIN_STACK_PREFIX"
	fi

	mkdir -p "$CROSS_SRC" "$CROSS_BUILD" "$CROSS_LOG" "$WIN_STACK_PREFIX"
	return $missing
}

cross_print_env() {
	cat <<EOF
cross-env: target      $CROSS_TRIPLET ($XARCH, posix threads, MSVCRT class)
cross-env: stack       $WIN_STACK_PREFIX
cross-env: host tools  $WIN_STACK_HOST
cross-env: sources     $CROSS_SRC
cross-env: builds      $CROSS_BUILD
cross-env: logs        $CROSS_LOG
cross-env: compiler    $CC
cross-env: pkg-config  $PKG_CONFIG_LIBDIR
EOF
}

# Only run the report when executed, not when sourced.
if [ "$_cross_env_sourced" = 0 ]; then
	cross_print_env
	echo
	if cross_check; then
		echo "cross-env: toolchain looks complete"
	else
		echo "cross-env: incomplete (see warnings above)"
		exit 1
	fi
fi
