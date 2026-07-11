#!/usr/bin/env bash
set -euo pipefail

# RELEASE_EPOCH_SECONDS: optional Unix epoch for deterministic tests of the same date command.
if [[ -n "${RELEASE_EPOCH_SECONDS:-}" ]]; then
  DATE_TAG="$(TZ=Asia/Tokyo date -d "@${RELEASE_EPOCH_SECONDS}" +%Y_%m_%d)"
else
  DATE_TAG="$(TZ=Asia/Tokyo date +%Y_%m_%d)"
fi

RELEASE_TITLE="ver ${DATE_TAG}"
ZIP_NAME="release_${DATE_TAG}.zip"

if [[ -z "${RUNNER_TEMP:-}" ]]; then
  echo "RUNNER_TEMP is required" >&2
  exit 1
fi

ZIP_PATH="${RUNNER_TEMP}/${ZIP_NAME}"
ASSETS_FILE=".github/release-assets.txt"

{
  echo "date_tag=${DATE_TAG}"
  echo "release_title=${RELEASE_TITLE}"
  echo "zip_name=${ZIP_NAME}"
  echo "zip_path=${ZIP_PATH}"
  echo "assets_file=${ASSETS_FILE}"
}

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "date_tag=${DATE_TAG}"
    echo "release_title=${RELEASE_TITLE}"
    echo "zip_name=${ZIP_NAME}"
    echo "zip_path=${ZIP_PATH}"
    echo "assets_file=${ASSETS_FILE}"
  } >> "${GITHUB_OUTPUT}"
fi
