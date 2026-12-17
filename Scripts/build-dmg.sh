#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

echo "==> Building MacPhotosClean.app (release)..."
bash "${SCRIPT_DIR}/build-app.sh"

APP_DIR="${ROOT_DIR}/build/MacPhotosClean.app"
DMG_PATH="${ROOT_DIR}/build/MacPhotosClean.dmg"
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/macphotosclean-dmg.XXXXXX")"
trap 'rm -rf "${STAGE_DIR}"' EXIT

if [[ ! -d "${APP_DIR}" ]]; then
    echo "Error: App bundle not found at ${APP_DIR}" >&2
    exit 1
fi

echo "==> Preparing DMG staging directory..."
cp -R "${APP_DIR}" "${STAGE_DIR}/MacPhotosClean.app"
ln -s /Applications "${STAGE_DIR}/Applications"

rm -f "${DMG_PATH}"
echo "==> Creating compressed UDZO DMG..."
hdiutil create \
    -volname "MacPhotosClean" \
    -srcfolder "${STAGE_DIR}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"

echo "==> Built DMG:"
ls -lh "${DMG_PATH}"
echo "${DMG_PATH}"
