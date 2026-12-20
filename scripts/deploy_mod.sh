#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GAME_BIN="/mnt/data/SteamLibrary/steamapps/common/PUKEY_GODDESS_SHOT_TRICK/PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64"
MOD_SRC="${REPO_ROOT}/mods/DrunkenGoddess1v1"
MODS_DIR="${GAME_BIN}/ue4ss/Mods"
MOD_DST="${MODS_DIR}/DrunkenGoddess1v1"
MODS_TXT="${MODS_DIR}/mods.txt"

if [[ ! -d "${MODS_DIR}" ]]; then
    echo "[deploy_mod] ERROR: ${MODS_DIR} not found. Run scripts/install_ue4ss.sh first." >&2
    exit 1
fi

rm -rf "${MOD_DST}"
ln -sfn "${MOD_SRC}" "${MOD_DST}"

touch "${MODS_TXT}"
if grep -qE '^DrunkenGoddess1v1[[:space:]]*:' "${MODS_TXT}"; then
    sed -i 's/^DrunkenGoddess1v1[[:space:]]*:.*/DrunkenGoddess1v1 : 1/' "${MODS_TXT}"
else
    # Insert before Keybinds if present, otherwise append
    if grep -q '^Keybinds[[:space:]]*:' "${MODS_TXT}"; then
        sed -i '/^Keybinds[[:space:]]*:/i DrunkenGoddess1v1 : 1' "${MODS_TXT}"
    else
        printf '\nDrunkenGoddess1v1 : 1\n' >> "${MODS_TXT}"
    fi
fi

echo "[deploy_mod] Deployed DrunkenGoddess1v1 -> ${MOD_DST}"
