#!/usr/bin/env python3
"""Windows lite tests: ai/windows/install-lite.ps1 installs the same Matt Pocock skills as the full setup,
and the rules it renders carry the lite notes.

Offline: a throwaway render folder. Nothing touches the real home. PowerShell is not needed.
Run: python3 ai/tests/test_windows_lite.py   (bash ai/tests/run.sh runs it too)
"""
import ast
import os
import re
import shutil
import subprocess
import sys
import tempfile

TESTS = os.path.dirname(os.path.realpath(__file__))
AI_DIR = os.path.dirname(TESTS)
WIN = os.path.join(AI_DIR, "windows")
FAILS = []


def main():
    for test in TESTS_LIST:
        try:
            test()
            print("ok   " + test.__name__)
        except AssertionError as exc:
            FAILS.append("%s: %s" % (test.__name__, exc))
            print("FAIL %s: %s" % (test.__name__, exc))
    print("%d windows lite tests failed" % len(FAILS))
    return 1 if FAILS else 0


def t_matt_skills_match_full_setup():
    """The lite list = the global links (tools.sh) + the project defaults and their callees (ai-start)."""
    ps1 = read(os.path.join(WIN, "install-lite.ps1"))
    block = re.search(r"\$MattSkills = @\((.*?)\)", ps1, re.S).group(1)
    lite = set(re.findall(r"'([\w-]+)'", block))

    tools = read(os.path.join(AI_DIR, "adapters", "tools.sh"))
    glob = set(re.search(r"for n in ([\w -]+); do\n.*?mattpocock", tools, re.S).group(1).split())

    start = read(os.path.join(AI_DIR, "bin", "ai-start"))
    defaults = set(ast.literal_eval(re.search(r"^DEFAULT_SKILLS = (\(.*?\))", start, re.S | re.M).group(1)))
    callees = ast.literal_eval(re.search(r"^SKILL_CALLEES = (\{.*?\})\n", start, re.S | re.M).group(1))
    called = {c for n in defaults for c in callees.get(n, ())}

    want = glob | defaults | called
    assert lite == want, "missing %s, extra %s" % (sorted(want - lite), sorted(lite - want))


def t_render_and_notes():
    """ai-render --out works for the lite profile, and the lite notes follow STE (no em dash, short sentences)."""
    out = tempfile.mkdtemp(prefix="ai-lite-tests-")
    try:
        subprocess.run([sys.executable, os.path.join(AI_DIR, "bin", "ai-render"), "--out", out, "--profile", "dev-mac"],
                       check=True, stdout=subprocess.DEVNULL)
        assert os.path.getsize(os.path.join(out, "AGENTS.md")) > 1000, "rendered AGENTS.md is too small"
    finally:
        shutil.rmtree(out, ignore_errors=True)

    notes = read(os.path.join(WIN, "lite-notes.md"))
    assert "\u2014" not in notes, "em dash in lite-notes.md"
    for sentence in re.split(r"[.:]\s", notes):
        assert len(sentence.split()) <= 25, "sentence over 25 words: %r" % sentence


def read(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()


TESTS_LIST = [t_matt_skills_match_full_setup, t_render_and_notes]

if __name__ == "__main__":
    sys.exit(main())
