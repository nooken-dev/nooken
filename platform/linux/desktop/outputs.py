#!/usr/bin/env python3
"""Forward shortcuts from older /etc/puffin-bay/desktop/session installations."""

import os
from pathlib import Path
import sys

if __name__ == "__main__":
    program = Path(__file__).resolve().parents[3] / "build/island/bin/puffin-outputs"
    os.execv(program, [str(program), *sys.argv[1:]])
