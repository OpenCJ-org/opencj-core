#!/usr/bin/env python3
"""Fail when the generated mapper page or the API table's generated sections are stale."""

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

if __name__ == "__main__":
    sys.exit(subprocess.call(
        [sys.executable, "-B", str(ROOT / "dev-tools/scripts/build_mapper_docs.py"), "--check"],
        cwd=ROOT,
    ))
