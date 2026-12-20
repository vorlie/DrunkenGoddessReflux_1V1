#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GAME_BIN="/mnt/data/SteamLibrary/steamapps/common/PUKEY_GODDESS_SHOT_TRICK/PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64"
CACHE_DIR="${REPO_ROOT}/.cache"
UE4SS_ZIP_NAME="zDEV-UE4SS_v4.0.0-49-gb35c8f21.zip"
UE4SS_URL="https://github.com/UE4SS-RE/RE-UE4SS/releases/download/experimental-latest/${UE4SS_ZIP_NAME}"
UE4SS_ZIP="${CACHE_DIR}/${UE4SS_ZIP_NAME}"

mkdir -p "${CACHE_DIR}"

if [[ ! -f "${UE4SS_ZIP}" ]]; then
    echo "[install_ue4ss] Downloading ${UE4SS_ZIP_NAME}..."
    curl -fL -o "${UE4SS_ZIP}" "${UE4SS_URL}"
else
    echo "[install_ue4ss] Using cached ${UE4SS_ZIP}"
fi

echo "[install_ue4ss] Archive top-level entries:"
unzip -l "${UE4SS_ZIP}" | head -n 25 || true

TMP_EXTRACT="$(mktemp -d)"
trap 'rm -rf "${TMP_EXTRACT}"' EXIT

unzip -q -o "${UE4SS_ZIP}" -d "${TMP_EXTRACT}"

if [[ -f "${TMP_EXTRACT}/dwmapi.dll" && -d "${TMP_EXTRACT}/ue4ss" ]]; then
    cp -f "${TMP_EXTRACT}/dwmapi.dll" "${GAME_BIN}/dwmapi.dll"
    rm -rf "${GAME_BIN}/ue4ss"
    cp -r "${TMP_EXTRACT}/ue4ss" "${GAME_BIN}/ue4ss"
elif [[ -f "${TMP_EXTRACT}/dwmapi.dll" ]]; then
    # Older flat layout fallback
    mkdir -p "${GAME_BIN}/ue4ss"
    cp -f "${TMP_EXTRACT}/dwmapi.dll" "${GAME_BIN}/dwmapi.dll"
    shopt -s dotglob
    for item in "${TMP_EXTRACT}"/*; do
        base="$(basename "${item}")"
        if [[ "${base}" != "dwmapi.dll" ]]; then
            cp -r "${item}" "${GAME_BIN}/ue4ss/"
        fi
    done
    shopt -u dotglob
else
    echo "[install_ue4ss] ERROR: Unexpected archive layout (dwmapi.dll not found at root)." >&2
    exit 1
fi

INI="${GAME_BIN}/ue4ss/UE4SS-settings.ini"
if [[ -f "${INI}" ]]; then
    echo "[install_ue4ss] Configuring ${INI}"
    python3 - "${INI}" <<'PY'
import re, sys
path = sys.argv[1]
text = open(path, "r", encoding="utf-8", errors="replace").read()
def set_kv(src, key, val):
    pat = re.compile(rf"^(\s*{re.escape(key)}\s*=\s*).*$", re.MULTILINE)
    if pat.search(src):
        return pat.sub(rf"\g<1>{val}", src)
    return src
text = set_kv(text, "ConsoleEnabled", "1")
text = set_kv(text, "GuiConsoleEnabled", "0")
text = set_kv(text, "EnableHotReloadSystem", "1")
open(path, "w", encoding="utf-8").write(text)
PY
fi

echo "[install_ue4ss] Done. Installed dwmapi.dll and ue4ss/ into ${GAME_BIN}"
