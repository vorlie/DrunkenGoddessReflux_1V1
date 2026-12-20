#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "[build_native] Building Linux target -> build/linux/"
cmake -S "${REPO_ROOT}/native/dg_net" -B "${REPO_ROOT}/build/linux" -G Ninja
cmake --build "${REPO_ROOT}/build/linux"

echo "[build_native] Building Windows x64 target -> build/win64/"
cmake -S "${REPO_ROOT}/native/dg_net" -B "${REPO_ROOT}/build/win64" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="${REPO_ROOT}/native/dg_net/cmake/toolchain-mingw64.cmake"
cmake --build "${REPO_ROOT}/build/win64"

echo "[build_native] Outputs:"
ls -lh "${REPO_ROOT}/build/linux/dg_net_bridge" \
       "${REPO_ROOT}/build/win64/dg_net.dll" \
       "${REPO_ROOT}/build/win64/dg_net_bridge.exe"
