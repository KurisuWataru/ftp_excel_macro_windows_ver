#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ASSETS_FILE="${1:?assets file path is required}"
ZIP_PATH="${2:?zip path is required}"

exec python3 "${SCRIPT_DIR}/create-release-zip.py" "${ASSETS_FILE}" "${ZIP_PATH}"
