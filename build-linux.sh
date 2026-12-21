#!/usr/bin/env bash
# Build the Linux (X11) version: build/glassy
#   Debian/Ubuntu: sudo apt install build-essential libx11-dev libxext-dev libxi-dev
#   Fedora:        sudo dnf install gcc libX11-devel libXext-devel libXi-devel
#   Arch:          sudo pacman -S base-devel libx11 libxext libxi
set -euo pipefail
cd "$(dirname "$0")"

CC="${CC:-cc}"
mkdir -p build
"$CC" -O2 -Wall -Wextra -std=c11 -D_GNU_SOURCE \
  src/glassy_linux.c -o build/glassy \
  -lX11 -lXext -lXi -lm

echo "Built build/glassy"
