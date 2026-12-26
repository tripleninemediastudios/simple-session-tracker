"""Tests for the addon, without the game: real Lua 5.1 (through lupa) and a fake WoW client.

    python tests/run.py                  everything
    python tests/run.py -k repair        only tests whose name contains "repair"
    python tests/run.py --addon PATH     another working copy (the tests here, the addon there)

Exits 1 when anything fails. Needs lupa (tests/requirements.txt), installed normally or into tests/.lib.
"""
import argparse
import os
import re
import struct
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
NAME = "SimpleSessionTracker"
MAX_LOCALS, MAX_UPVALUES = 200, 60  # Lua 5.1's own limits (LUAI_MAXVARS, LUAI_MAXUPVALUES)
WARN_LOCALS, WARN_UPVALUES = 195, 58
CI = os.environ.get("GITHUB_ACTIONS") == "true"

failures = []


def say(text=""):
    print(text, flush=True)


def fail(what, detail=""):
    failures.append(what)
    say(f"FAIL  {what}" + (f"\n      {detail}" if detail else ""))
    if CI:
        say(f"::error::{what}" + (f": {detail}" if detail else ""))


def warn(text):
    say(f"warn  {text}")
    if CI:
        say(f"::warning::{text}")


# ---------------------------------------------------------------- packaging files

def toc_files(addon):
    lines = (addon / f"{NAME}.toc").read_text(encoding="utf-8-sig").splitlines()
    return [l.strip().replace("\\", "/") for l in lines if l.strip() and not l.lstrip().startswith("#")]


def real_file(addon, rel):
    """The file exists under exactly this name (upper and lower case matter on Linux, not on Windows)."""
    at = addon
    for part in rel.split("/"):
        if not at.is_dir() or part not in os.listdir(at):
            return False
        at = at / part
    return at.is_file()


def check_files(addon):
    toc = toc_files(addon)
    if not toc:
        fail("the .toc lists no files")
    for f in toc:
        if not real_file(addon, f):
            fail(f".toc lists {f}, which doesn't exist")
    for f in sorted(p.name for p in addon.glob("*.lua")):
        if f not in toc:
            fail(f"{f} is not in the .toc, so the game never loads it")
    text = (addon / f"{NAME}.toc").read_text(encoding="utf-8-sig")
    for key, name in (("SavedVariables", f"{NAME}AccountDB"), ("SavedVariablesPerCharacter", f"{NAME}DB")):
        line = re.search(rf"^## {key}:(.*)$", text, re.M)
        if not line or name not in re.split(r"[\s,]+", line.group(1)):
            fail(f"the .toc doesn't list {name} under {key}, so the game never saves it")
    needed = [f"{NAME}.toc"] + toc
    icon = re.search(r"^## IconTexture:\s*(.+?)\s*$", text, re.M)
    if icon:
        base = icon.group(1).replace("\\", "/").split(f"AddOns/{NAME}/")[-1]
        found = [base + ext for ext in ("", ".tga", ".blp") if real_file(addon, base + ext)]
        needed += found
        if not found:
            fail(f"the .toc's icon {base} doesn't exist")
    cmd = addon / "dev-install.cmd"
    if cmd.is_file():
        copied = {c.replace("\\", "/") for c in re.findall(r'^\s*copy\s.*?"%~dp0([^"]+)"', cmd.read_text(), re.M | re.I)}
        for f in needed:
            if f not in copied:
                fail(f"dev-install.cmd doesn't copy {f}")
    meta = addon / ".pkgmeta"
    if meta.is_file():
        block = re.search(r"^ignore:\s*\n((?:[ \t]+-.*\n?|[ \t]*\n)*)", meta.read_text(), re.M)
        ignored = re.findall(r"-\s*(\S+)", block.group(1)) if block else []
        for f in needed:
            if any(f == i or f.startswith(i.rstrip("/") + "/") for i in ignored):
                fail(f".pkgmeta leaves {f} out of the zip")
        if (addon / "tests").is_dir() and "tests" not in ignored:
            fail(".pkgmeta doesn't leave tests out of the zip")
    say(f"files     {len(toc)} Lua files in the .toc")
    return toc


# ---------------------------------------------------------------- compile, and how close to Lua's limits

class Dump:
    """Reads a Lua 5.1 bytecode dump: locals, upvalues and globals written, per function."""

    def __init__(self, data):
        self.d, self.at = data, 12
        if data[:5] != b"\x1bLua\x51":
            raise ValueError("not a Lua 5.1 dump")
        self.end = "<" if data[6] else ">"
        self.int, self.size, self.num = data[7], data[8], data[10]
        self.functions = []
        self.function(None)

    def raw(self, n):
        self.at += n
        return self.d[self.at - n:self.at]

    def number(self, n):
        return struct.unpack(self.end + {4: "I", 8: "Q"}[n], self.raw(n))[0]

    def string(self):
        n = self.number(self.size)
        return self.raw(n)[:-1].decode("utf-8", "replace") if n else ""

    def function(self, parent):
        self.string()
        line, _ = self.number(self.int), self.number(self.int)
        upvalues = self.raw(4)[0]
        code = [self.number(4) for _ in range(self.number(self.int))]
        const = []
        for _ in range(self.number(self.int)):
            kind = self.raw(1)[0]
            const.append(self.raw(1) if kind == 1 else self.raw(self.num) if kind == 3 else self.string() if kind == 4 else None)
        here = {"line": line, "upvalues": upvalues}
        self.functions.append(here)
        for _ in range(self.number(self.int)):
            self.function(here)
        for _ in range(self.number(self.int)):
            self.number(self.int)
        steps = {}
        for _ in range(self.number(self.int)):
            self.string()
            start, stop = self.number(self.int), self.number(self.int)
            steps[start] = steps.get(start, 0) + 1
            steps[stop] = steps.get(stop, 0) - 1
        for _ in range(self.number(self.int)):
            self.string()
        now = most = 0
        for pc in sorted(steps):
            now += steps[pc]
            most = max(most, now)
        here["locals"] = most
        here["sets"] = {const[i >> 14] for i in code if i & 63 == 7}  # SETGLOBAL


def check_lua(addon, lua51):
    lua = lua51.LuaRuntime(encoding=None)
    dump = lua.eval(b"function(src, name) local f, e = loadstring(src, name) if not f then return nil, e end return string.dump(f) end")
    for path in sorted(addon.glob("*.lua")):
        out = dump(path.read_bytes(), b"@" + path.name.encode())
        if isinstance(out, tuple):
            fail(f"{path.name} doesn't compile", out[1].decode("utf-8", "replace"))
            continue
        funcs = Dump(out).functions
        most_l, most_u = max(funcs, key=lambda f: f["locals"]), max(funcs, key=lambda f: f["upvalues"])

        def where(f):
            return f"line {f['line']}" if f["line"] else "main chunk"
        say(f"limits    {path.name}: locals {most_l['locals']}/{MAX_LOCALS} ({where(most_l)}), "
            f"upvalues {most_u['upvalues']}/{MAX_UPVALUES} ({where(most_u)})")
        for f in funcs:
            if f["locals"] >= WARN_LOCALS:
                warn(f"{path.name}, {where(f)}: {f['locals']} of {MAX_LOCALS} locals used, {MAX_LOCALS - f['locals']} left")
            if f["upvalues"] >= WARN_UPVALUES:
                warn(f"{path.name}, {where(f)}: {f['upvalues']} of {MAX_UPVALUES} upvalues used, {MAX_UPVALUES - f['upvalues']} left")
        for name in sorted(set().union(*(f["sets"] for f in funcs))):
            if not re.match(rf"SLASH_|{NAME}", name):
                fail(f"{path.name} writes the global {name} (a missing local?)")


# ---------------------------------------------------------------- the tests

def runtime(addon, toc, lua51, case):
    """A fresh Lua with the fake client and one file of tests. The addon itself is loaded by the test (Login)."""
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    host = lua.table()
    host.stubs = (HERE / "stubs.lua").read_bytes()
    files = lua.table()
    for i, f in enumerate(toc, 1):
        src = (addon / f).read_bytes()
        if f == f"{NAME}.lua":  # a way in for the tests: nothing in the shipped file changes
            src += b"\n_SST = { spend = spend, SetView = SetView, Render = Render }\n"
        files[i] = lua.table(name=f, src=src)
    host.files = files
    lua.globals().HOST = host
    for path in (HERE / "harness.lua", case):
        done = lua.eval("function(src, name) local f, e = loadstring(src, name) if not f then return e end "
                        "local ok, err = xpcall(f, debug.traceback) if not ok then return err end end")(path.read_bytes(), "@" + path.name)
        if done:
            raise RuntimeError(done)
    return lua


def run_tests(addon, toc, lua51, only, verbose):
    counts = {"passed": 0, "failed": 0, "known": 0, "checks": 0}
    for case in sorted((HERE / "cases").glob("*.lua")):
        try:
            names = list(runtime(addon, toc, lua51, case).globals().T.names().values())
        except (RuntimeError, lua51.LuaError) as err:
            fail(f"tests/cases/{case.name} doesn't load", str(err))
            continue
        for name in names:
            title = f"{case.stem}: {name}"
            if only and only.lower() not in title.lower():
                continue
            res = runtime(addon, toc, lua51, case).globals().T.run(name)
            problems = list(res.problems.values())
            counts["checks"] += res.checks
            if verbose:
                for note in res.notes.values():
                    say(f"note  {title}: {note}")
            if res.known:
                if problems:
                    counts["known"] += 1
                    say(f"known {title} ({res.known})")
                    for p in problems if verbose else []:
                        say(f"      {p}")
                else:
                    counts["passed"] += 1
                    warn(f"{title}: passes now, so it's no longer a known failure (change T.known to T.test)")
            elif problems:
                counts["failed"] += 1
                fail(title, "\n      ".join(problems))
            else:
                counts["passed"] += 1
                if verbose:
                    say(f"ok    {title}")
    if counts["passed"] + counts["known"] + counts["failed"] == 0:
        fail("no tests ran")
    say(f"tests     {counts['passed']} passed, {counts['failed']} failed, {counts['known']} known failures "
        f"({counts['checks']} checks)")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--addon", type=Path, default=HERE.parent, help="the addon's folder (default: this copy)")
    ap.add_argument("--lib", type=Path, default=HERE / ".lib", help="a folder with lupa in it, if it isn't installed")
    ap.add_argument("-k", dest="only", help="only tests whose name contains this")
    ap.add_argument("-v", dest="verbose", action="store_true", help="list every test")
    args = ap.parse_args()
    if args.lib.is_dir():
        sys.path.insert(0, str(args.lib.resolve()))
    try:
        from lupa import lua51
    except ImportError as err:
        say(f"lupa with Lua 5.1 is missing ({err}). See \"Tests\" in README.md.")
        return 2
    began, addon = time.time(), args.addon.resolve()
    toc = check_files(addon)
    check_lua(addon, lua51)
    if failures:
        say("skipped   the tests: fix the above first")
    else:
        run_tests(addon, toc, lua51, args.only, args.verbose)
    say(f"{'FAILED: ' + str(len(failures)) + ' problem(s)' if failures else 'OK'} in {time.time() - began:.1f}s")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
