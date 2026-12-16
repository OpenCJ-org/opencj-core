#!/usr/bin/env bash
set -euo pipefail
cd /workspace/cod4x-server
mkdir -p bin obj lib
# A clean build avoids reusing objects compiled on another host or compiler,
# and objects from an older makefile that have no header dependency files.
make clean_all
make DEBUG=true
ldd /workspace/cod4x-server/bin/cod4x18_dedrun
