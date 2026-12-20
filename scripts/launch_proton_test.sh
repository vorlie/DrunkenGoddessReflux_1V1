#!/usr/bin/env bash
set -euo pipefail

TIMEOUT_SECS=""
if [[ "${1:-}" == "--timeout" && -n "${2:-}" ]]; then
    TIMEOUT_SECS="$2"
fi

PROTON="/home/vorlie/.local/share/Steam/compatibilitytools.d/GE-Proton11-17-x86_64/proton"
GAME_EXE="/mnt/data/SteamLibrary/steamapps/common/PUKEY_GODDESS_SHOT_TRICK/PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64/PUKEY_GODDESS_SHOT_TRICK-Win64-Shipping.exe"

export STEAM_COMPAT_DATA_PATH="/mnt/data/SteamLibrary/steamapps/compatdata/4150720"
export STEAM_COMPAT_CLIENT_INSTALL_PATH="/home/vorlie/.local/share/Steam"
export SteamAppId="4150720"
export SteamGameId="4150720"
export WINEDLLOVERRIDES="dwmapi=n,b"

if [[ -n "${TIMEOUT_SECS}" ]]; then
    echo "[launch_proton_test] Launching game under Proton for ${TIMEOUT_SECS}s smoke test..."
    set +e
    timeout --kill-after=5 "${TIMEOUT_SECS}" "${PROTON}" run "${GAME_EXE}"
    RC=$?
    set -e
    pkill -f "PUKEY_GODDESS_SHOT_TRICK-Win64-Shipping.exe" 2>/dev/null || true
    echo "[launch_proton_test] Exit code: ${RC}"
else
    echo "[launch_proton_test] Launching game under Proton..."
    exec "${PROTON}" run "${GAME_EXE}"
fi
