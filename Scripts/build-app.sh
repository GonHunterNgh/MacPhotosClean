#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

CONFIG="release"
if [[ "${1:-}" == "--debug" ]]; then
    CONFIG="debug"
fi

echo "==> Building MacPhotosClean (${CONFIG})..."
swift build -c "${CONFIG}" --product MacPhotosClean

BIN_DIR="$(swift build -c "${CONFIG}" --show-bin-path)"
EXECUTABLE="${BIN_DIR}/MacPhotosClean"

if [[ ! -f "${EXECUTABLE}" ]]; then
    echo "Error: Built executable not found at ${EXECUTABLE}" >&2
    exit 1
fi

APP_DIR="${ROOT_DIR}/build/MacPhotosClean.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${EXECUTABLE}" "${MACOS_DIR}/MacPhotosClean"
chmod +x "${MACOS_DIR}/MacPhotosClean"
cp "${ROOT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"

if [[ -f "${ROOT_DIR}/Resources/AppIcon.icns" ]]; then
    cp "${ROOT_DIR}/Resources/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
fi

if [[ -d "${ROOT_DIR}/Resources/Models/FaceIdentity.mlmodelc" ]]; then
    mkdir -p "${RESOURCES_DIR}/Models"
    rm -rf "${RESOURCES_DIR}/Models/FaceIdentity.mlmodelc"
    cp -R "${ROOT_DIR}/Resources/Models/FaceIdentity.mlmodelc" "${RESOURCES_DIR}/Models/FaceIdentity.mlmodelc"
fi

echo "==> Validating Info.plist..."
plutil -lint "${CONTENTS_DIR}/Info.plist"

echo "==> Signing ${APP_DIR}..."
codesign --force --deep --sign - "${APP_DIR}"
touch "${APP_DIR}"

echo "==> Built app bundle:"
echo "${APP_DIR}"
