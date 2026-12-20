#!/usr/bin/env python3
"""Put the page's files together.

usage: make_site.py OUT_DIRECTORY

Copies web/site/ (the page itself) there, and beside it the design's Verilog for the page's
source pane: the files info.yaml names, in its order (project.v first), then the tables they
include (src/*.vh).  sources.json is the list the page reads.  The model, fp_model.wasm, is the
Makefile's to put there.
"""
import json
import pathlib
import re
import shutil
import sys

here = pathlib.Path(__file__).resolve().parent
root = here.parent
out = pathlib.Path(sys.argv[1])
(out / "src").mkdir(parents=True, exist_ok=True)

# The page.
for path in sorted((here / "site").iterdir()):
    shutil.copyfile(path, out / path.name)

# The sources, as info.yaml lists them: the lines of the form  - "name.v"  under source_files.
listed = re.search(r"^\s*source_files:\s*\n((?:\s*-\s*\"[^\"]+\"\s*\n)+)", (root / "info.yaml").read_text(), re.M)
names = re.findall(r"\"([^\"]+)\"", listed.group(1))
names += sorted(path.name for path in (root / "src").glob("*.vh"))
for name in names:
    shutil.copyfile(root / "src" / name, out / "src" / name)
(out / "sources.json").write_text(json.dumps(names, indent=1) + "\n")
print("the page is in", out, "with", len(names), "source files")
