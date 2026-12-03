#!/usr/bin/env python3
"""Check the -D/-- arguments of the stack table against the pinned sources.

Reads the library table of tools/x-win/stack-build.sh from stdin, one
"name|version|buildsystem|stage|kind|url|sha256|args" line per library, and
compares every option in the args column with the build files inside the
pinned archive:

  meson      meson_options.txt / meson.options: name, type and combo choices
  waf        add_option('--x') and add_option_enable_disable(ctx, 'x', ...)
  cmake      option() and set(... CACHE BOOL) in every CMakeLists.txt/*.cmake
  autotools  AC_ARG_ENABLE/AC_ARG_WITH of every configure.ac plus the help
             strings of the generated configure scripts (gettext spreads its
             options over 38 files, so the top-level one is not enough)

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
import sys
import tarfile

BUILD_SYSTEMS = ("cmake", "meson", "autotools", "waf")
FATAL = ("meson", "waf")
CMAKE_BUILTIN = {"BUILD_SHARED_LIBS", "BUILD_STATIC_LIBS", "BUILD_TESTING"}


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
            else:
                # older meson files use a single space separated string
                match = re.search(r"choices\s*[:=]\s*'([^']*)'", body)
                if match:
                    choices = match.group(1).split()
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
        try:
            text = tf.extractfile(member).read().decode("utf-8", "replace")
        except (KeyError, AttributeError):
            continue
        found |= set(re.findall(r"option\s*\(\s*([A-Za-z0-9_]+)", text, re.I))
        found |= set(re.findall(r"set\s*\(\s*([A-Za-z0-9_]+)\s+[^\n()]*CACHE\s+BOOL", text, re.I))
    return found | CMAKE_BUILTIN


def autotools_options(tf):
    """AC_ARG_ENABLE/WITH names of the whole tree plus the literal help strings
    of the generated configure scripts."""
    found = set()
    for member in tf.getmembers():
        if not member.isfile():
            continue
        if member.name.split("/")[-1] not in ("configure.ac", "configure.in", "configure"):
            continue
        try:
            text = tf.extractfile(member).read().decode("utf-8", "replace")
        except (KeyError, AttributeError):
            continue
        found |= set(re.findall(r"AC_ARG_(?:ENABLE|WITH)\(\[?([a-z0-9+-]+)", text))
        found |= set(re.findall(r"--(?:enable|disable|with|without)-([a-z0-9][a-z0-9+-]*)", text))
    return found


def waf_options(tf):
    found = set()
    for member in tf.getmembers():
        if not member.isfile() or member.name.split("/")[-1] != "wscript":
            continue
        text = tf.extractfile(member).read().decode("utf-8", "replace")
        found |= set(re.findall(r"add_option\(\s*'--([a-z0-9-]+)", text))
        found |= set(re.findall(r"add_option_enable_disable\(\s*\w+\s*,\s*'([a-z0-9-]+)'", text))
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
        return re.sub(r"^--(?:enable|disable|with|without)-", "", arg), None
    return None, None


def parse_table(text):
    for line in text.splitlines():
        fields = line.split("|")
        if len(fields) != 8 or re.fullmatch(r"[A-Za-z0-9+._-]+", fields[0]) is None:
            continue
        name, version, build_system, _stage, _kind, url, _sha, args = fields
        if build_system not in BUILD_SYSTEMS or not args.strip():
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

        for arg in args.split():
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
