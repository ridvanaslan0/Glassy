#!/usr/bin/env bash
# Cross-compile Glassy.exe on Linux/macOS (needs mingw-w64) or from an MSYS2 shell.
#   Ubuntu/Debian: sudo apt install mingw-w64
#   Fedora:        sudo dnf install mingw64-gcc
#   macOS:         brew install mingw-w64
# Tool names are auto-detected: the prefixed cross tools if present, otherwise plain gcc/windres.
set -euo pipefail
cd "$(dirname "$0")"

if [ -z "${CC:-}" ]; then
  if command -v x86_64-w64-mingw32-gcc >/dev/null 2>&1; then CC=x86_64-w64-mingw32-gcc; else CC=gcc; fi
fi
if [ -z "${WINDRES:-}" ]; then
  if command -v x86_64-w64-mingw32-windres >/dev/null 2>&1; then WINDRES=x86_64-w64-mingw32-windres; else WINDRES=windres; fi
fi

mkdir -p build
(cd resources && "$WINDRES" glassy.rc -O coff -o ../build/glassy_res.o)
"$CC" -O2 -Wall -municode -mwindows -static -s \
  src/glassy.c build/glassy_res.o -o build/Glassy.exe \
  -lcomctl32 -lgdi32 -luser32 -lshell32 -ladvapi32 -lwinmm -ldwmapi -lm

echo "Built build/Glassy.exe"
