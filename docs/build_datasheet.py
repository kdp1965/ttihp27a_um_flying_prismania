#!/usr/bin/env python3
"""This project's pages of the Tiny Tapeout datasheet, built the way the shuttle builds them, to
see how docs/info.md lays out: info.md through pandoc to Typst with the tools' own DocsHelper,
into the tools' project template (tt/docs/user_project.typ.mustache), compiled with the
template's fonts.  Needs pandoc and typst.  Run from the project's top directory:

    python docs/build_datasheet.py out/datasheet.pdf

It writes docs/doc.typ on the way (not kept in git).

The tools import GitPython, which runs git once as it is imported and fails if that fails (it
does under an x86 Python on an Apple silicon Mac).  Nothing here uses git, so GitPython is
pointed at no git at all and told not to mind.
"""
import os
os.environ.setdefault("GIT_PYTHON_GIT_EXECUTABLE", "/no/git/needed")
os.environ.setdefault("GIT_PYTHON_REFRESH", "quiet")
import pathlib, subprocess, sys, yaml
sys.path.insert(0, "tt")
from doc_utils import DocsHelper

info_yaml = yaml.safe_load(open("info.yaml"))
project = info_yaml["project"]
index = {"address": 0, "clock_hz": project["clock_hz"], "repo": "https://github.com/kdp1965/ttihp27a_um_pettit_fancy_prisms",
         "macro": project["top_module"], "analog_pins": [], "pinout": info_yaml["pinout"]}
info = DocsHelper.format_project_info(info_yaml, index)
template = open("tt/docs/user_project.typ.mustache").read()
content = DocsHelper.populate_template_tags(info=info, danger_info={}, docs=DocsHelper.get_docs_as_typst("docs/info.md"))
DocsHelper.write_doc(path="docs/doc.typ", template=template, content=content)
run = subprocess.run(["typst", "compile", "--root", ".", "--font-path", "tt/docs/typst/resources/fonts", "docs/doc.typ", sys.argv[1]], capture_output=True, text=True)
print(run.stdout, run.stderr[-6000:])
print("exit", run.returncode)
