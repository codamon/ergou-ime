#!/usr/bin/env python3
# ergou-ime — keep the website's version number in step with project.yml.
# SPDX-License-Identifier: GPL-3.0-only
#
#   python3 scripts/site-version.py           write MARKETING_VERSION into site/
#   python3 scripts/site-version.py --check   exit 1 if the site shows another version
#
# Every element in site/index.html and site/en/index.html that carries the
# `data-version` attribute holds the version and nothing else. This script
# only changes those; the feature text on the site is written by hand (see
# CLAUDE.md, "升级版本后更新官网").
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PAGES = [ROOT / "site" / "index.html", ROOT / "site" / "en" / "index.html"]
SPOT = re.compile(r"(<[a-z]+\b[^<>]*\bdata-version\b[^<>]*>)([^<]*)")


def marketing_version() -> str:
    match = re.search(r'^\s*MARKETING_VERSION:\s*"?([0-9][0-9.]*)"?\s*$',
                      (ROOT / "project.yml").read_text(encoding="utf-8"), re.M)
    if not match:
        sys.exit("no MARKETING_VERSION in project.yml")
    return match.group(1)


def main() -> int:
    check = "--check" in sys.argv[1:]
    version = marketing_version()
    stale = False
    for page in PAGES:
        text = page.read_text(encoding="utf-8")
        found = SPOT.findall(text)
        if not found:
            sys.exit(f"{page.relative_to(ROOT)}: no data-version element")
        shown = sorted({value for _, value in found})
        if shown == [version]:
            continue
        stale = True
        if check:
            print(f"{page.relative_to(ROOT)}: shows {', '.join(shown)}, project.yml says {version}")
        else:
            page.write_text(SPOT.sub(lambda m: m.group(1) + version, text), encoding="utf-8")
            print(f"{page.relative_to(ROOT)}: {', '.join(shown)} -> {version}")
    if check and stale:
        print("run: python3 scripts/site-version.py, then update the feature text and deploy the site")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
