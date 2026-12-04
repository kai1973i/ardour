#!/usr/bin/env python3
"""Check the -D/-- arguments of the stack table against the pinned sources.

Reads the library table of tools/x-win/stack-build.sh from stdin, one
"name|version|buildsystem|stage|kind|url|sha256|args" line per library, and
compares every option in the args column with the build files inside the
pinned archive:

  meson      meson_options.txt / meson.options: name, type and combo choices
  waf        add_option('--x') and add_option_enable_disable(ctx, 'x', ...)
  cmake      option() and set(... CACHE BOOL) in every CMakeLists.txt/*.cmake
  autotools  the --enable/--disable/--with/--without help strings of the
             generated configure scripts

Meson and waf refuse unknown options, so those findings are errors and the
exit status is 1. CMake and autotools only warn, so those are hints.

Normally run through the stack builder:

    tools/x-win/stack-build.sh --check-options [--strict]

Standalone, with the raw pin table on stdin:

    tools/x-win/stack-build.sh --print-table | tools/x-win/check-options.py ~/src
"""

import argparse
import pathlib
import re
import shlex
import sys
import tarfile

FATAL = ("meson", "waf")
# defined by cmake itself, so no option() in the project declares them
CMAKE_BUILTIN = {"BUILD_SHARED_LIBS", "BUILD_TESTING",
                "CMAKE_SHARED_LIBRARY_PREFIX"}


def meson_options(tf):
    """name -> (type, combo choices)"""
    for member in tf.getmembers():
        if member.name.split("/")[-1] not in ("meson_options.txt", "meson.options"):
            continue
        text = tf.extractfile(member).read().decode("utf-8", "replace")
        opts = {}
        starts = [(m.start(), m.group(1)) for m in re.finditer(r"option\(\s*'([^']+)'", text)]
        for i, (pos, name) in enumerate(starts):
            end = starts[i + 1][0] if i + 1 < len(starts) else len(text)
            body = text[pos:end]
            kind = re.search(r"type\s*:\s*'([a-z]+)'", body)
            choices = []
            match = re.search(r"choices\s*[:=]\s*\[(.*?)\]", body, re.S)
            if match:
                choices = re.findall(r"'([^']+)'", match.group(1))
            opts[name] = (kind.group(1) if kind else "?", choices)
        return opts
    return {}


def cmake_options(tf):
    found = set()
    for member in tf.getmembers():
        if not member.isfile():
            continue
        if not (member.name.endswith("CMakeLists.txt") or member.name.endswith(".cmake")):
            continue
        text = tf.extractfile(member).read().decode("utf-8", "replace")
        found |= set(re.findall(r"option\s*\(\s*([A-Za-z0-9_]+)", text, re.I))
        found |= set(re.findall(r"set\s*\(\s*([A-Za-z0-9_]+)\s+[^\n()]*CACHE\s+BOOL", text, re.I))
    return found | CMAKE_BUILTIN


def autotools_options(tf):
    """The --enable/--disable/--with/--without help strings of the generated
    configure scripts. Release tarballs always ship them, and unlike the
    AC_ARG macros of configure.ac they are complete: gettext spreads its
    options over 38 files, fftw declares shared/static only at configure
    time."""
    found = set()
    for member in tf.getmembers():
        if member.isfile() and member.name.split("/")[-1] == "configure":
            text = tf.extractfile(member).read().decode("utf-8", "replace")
            found |= set(re.findall(r"--(?:enable|disable|with|without)-([a-z0-9][a-z0-9+-]*)", text))
    return found


# waflib tools add these at configure time, so a tree that loads one of them
# accepts its options although no wscript mentions them.
TOOL_OPTIONS = {
    "gnu_dirs": {
        "prefix", "exec-prefix", "bindir", "sbindir", "libexecdir", "libdir",
        "includedir", "mandir", "datadir", "sysconfdir", "localstatedir",
        "sharedstatedir", "docdir", "htmldir", "dvidir", "pdfdir", "psdir",
        "localedir",
    },
    "waf_unit_test": {
        "notests", "alltests", "clear-failed", "testcmd", "dump-test-scripts",
    },
}


def waf_options(tf):
    found = set()
    for member in tf.getmembers():
        if not member.isfile() or member.name.split("/")[-1] != "wscript":
            continue
        text = tf.extractfile(member).read().decode("utf-8", "replace")
        found |= set(re.findall(r"add_option\(\s*'--([a-z0-9-]+)", text))
        found |= set(re.findall(r"add_option_enable_disable\(\s*\w+\s*,\s*'([a-z0-9-]+)'", text))
        for tool, options in TOOL_OPTIONS.items():
            if tool in text:
                found |= options
    # split_arg() drops the --enable/--disable/--with/--without prefix, so a
    # declared --with-target-platform has to answer to "target-platform" too.
    found |= {re.sub(r"^(?:enable|disable|with|without)-", "", option)
              for option in found}
    return found


PARSERS = {
    "meson": meson_options,
    "cmake": cmake_options,
    "autotools": autotools_options,
    "waf": waf_options,
}


def split_arg(arg):
    if arg.startswith("-D") and "=" in arg:
        key, value = arg[2:].split("=", 1)
        return key, value
    if arg.startswith("--"):
        # --opt=value and --opt value both occur in the table
        name, _, value = arg[2:].partition("=")
        return re.sub(r"^(?:enable|disable|with|without)-", "", name), value or None
    return None, None


def parse_table(text):
    for line in text.splitlines():
        fields = line.split("|")
        if len(fields) != 8 or re.fullmatch(r"[A-Za-z0-9+._-]+", fields[0]) is None:
            continue
        name, version, build_system, _stage, _kind, url, _sha, args = fields
        if build_system not in PARSERS or not args.strip():
            continue
        yield name, version, build_system, url, args


def check(table_text, srcdir, strict):
    """Return the exit status and print one line per finding."""
    errors, hints, skipped, checked = [], [], [], 0

    for name, version, build_system, url, args in parse_table(table_text):
        archive = pathlib.Path(srcdir) / ("%s-%s.tar.%s" % (name, version, url.rsplit(".", 1)[1]))
        if not archive.is_file():
            skipped.append(name)
            continue
        checked += 1
        with tarfile.open(archive) as tf:
            options = PARSERS[build_system](tf)

        # shlex, not split(): a row may quote an argument, and NAME=value
        # tokens are environment for the recipe rather than configure options.
        for arg in shlex.split(args):
            if re.match(r"^[A-Z_][A-Z0-9_]*=", arg):
                continue
            key, value = split_arg(arg)
            if key is None:
                continue
            if key not in options:
                if build_system in FATAL:
                    errors.append((name, arg, "unknown option"))
                else:
                    hints.append((name, arg))
                continue
            if build_system != "meson":
                continue
            kind, choices = options[key]
            if kind == "boolean" and value not in ("true", "false"):
                errors.append((name, arg, "needs true/false"))
            elif kind == "feature" and value not in ("enabled", "disabled", "auto"):
                errors.append((name, arg, "needs enabled/disabled/auto"))
            elif kind == "combo" and value not in choices:
                errors.append((name, arg, "needs one of: " + ", ".join(choices)))

    for name, arg, note in errors:
        sys.stdout.write("error: %s: %s (%s)\n" % (name, arg, note))
    for name, arg in hints:
        sys.stdout.write("hint:  %s: %s is not declared in this version "
                         "(cmake/autotools only warn)\n" % (name, arg))
    for name in skipped:
        sys.stdout.write("skip:  %s (source archive missing, run --fetch)\n" % name)
    if hints and not strict:
        sys.stdout.write("hint:  rerun with --strict to fail on hints and skipped archives\n")
    sys.stdout.write("---\n")
    sys.stdout.write("check-options: %d libraries checked, %d error(s), "
                     "%d hint(s), %d skipped\n"
                     % (checked, len(errors), len(hints), len(skipped)))
    if errors or (strict and (hints or skipped)):
        return 1
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Check the -D/-- arguments of the stack table against the "
                    "pinned archives. The table comes from stdin.")
    parser.add_argument("srcdir", help="source directory with the pinned archives ($CROSS_SRC)")
    parser.add_argument("--strict", action="store_true",
                        help="treat hints and missing archives as errors too")
    args = parser.parse_args(argv)
    return check(sys.stdin.read(), args.srcdir, args.strict)


if __name__ == "__main__":
    sys.exit(main())
