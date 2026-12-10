#!/usr/bin/env python3
"""Wrapper: run the gascity pack's script of the same name with PyYAML via uv."""
import os
import subprocess
import sys

here = os.path.dirname(os.path.abspath(__file__))
pack = subprocess.run([os.path.join(here, "pack-dir.sh")], capture_output=True, text=True).stdout.strip()
if not pack:
    sys.exit("wrapper: gascity pack scripts not found under ~/.gc/cache/repos")
target = os.path.join(pack, os.path.basename(__file__))
os.execv(os.path.join(here, "bin", "python3"), ["python3", "-I", target] + sys.argv[1:])
