#!/usr/bin/env bash
set -euo pipefail

# Builds the Japanese release-notes summary that is prepended to GitHub's
# auto-generated notes. The summary is derived deterministically from the Git
# history since the previous release tag (no external/AI service is used, so no
# usage cost is incurred). This deterministic body is also the guaranteed
# fallback for the best-effort AI overview (see merge-ai-summary.sh).
#
# Optionally also writes a digest of the same range (commit subjects + diffstat
# + a capped diff excerpt) that is fed to the AI overview step as its prompt.
#
# usage: generate-release-body.sh <date_tag> <body_output_path> [digest_output_path]

DATE_TAG="${1:?date tag is required}"
OUTPUT_PATH="${2:?output path is required}"
DIGEST_PATH="${3:-}"

# Cap the diff excerpt so the AI prompt stays within the free-tier input budget.
MAX_DIFF_LINES=200

# Most recent tag reachable from HEAD, excluding the tag we are about to
# create/update for today. Empty when there is no prior release tag.
PREV_TAG="$(git describe --tags --abbrev=0 --exclude "${DATE_TAG}" HEAD 2>/dev/null || true)"

changes_body=""
files_body=""

if [[ -z "${PREV_TAG}" ]]; then
  # No prior tag: emit an explicit reason instead of an empty summary.
  changes_body="- 前回リリースのタグが見つからないため、変更点の一覧は省略しました（初回リリースの可能性があります）。"
  files_body="- 前回リリースのタグが見つからないため、変更ファイルの一覧は省略しました。"
else
  range="${PREV_TAG}..HEAD"

  mapfile -t commits < <(git log --no-merges --format='%s' "${range}")
  if [[ "${#commits[@]}" -eq 0 ]]; then
    changes_body="- 前回リリース（${PREV_TAG}）以降のコミットがないため、変更点はありません。"
  else
    change_lines=()
    for subject in "${commits[@]}"; do
      change_lines+=("- ${subject}")
    done
    changes_body="$(printf '%s\n' "${change_lines[@]}")"
  fi

  # core.quotePath=false keeps non-ASCII (Japanese) file names readable.
  mapfile -t changed_files < <(git -c core.quotePath=false diff --name-only "${range}" | sort -u)
  file_lines=()
  for changed_file in "${changed_files[@]}"; do
    [[ -n "${changed_file}" ]] || continue
    file_lines+=("- \`${changed_file}\`")
  done
  if [[ "${#file_lines[@]}" -eq 0 ]]; then
    files_body="- 前回リリース（${PREV_TAG}）以降に変更されたファイルはありません。"
  else
    files_body="$(printf '%s\n' "${file_lines[@]}")"
  fi
fi

mkdir -p "$(dirname "${OUTPUT_PATH}")"
{
  printf '## 改修内容\n\n'
  printf '%s\n\n' "${changes_body}"
  printf '## 変更ファイル\n\n'
  printf '%s\n' "${files_body}"
} > "${OUTPUT_PATH}"

# Optional AI-input digest: raw material for the best-effort AI overview.
if [[ -n "${DIGEST_PATH}" ]]; then
  mkdir -p "$(dirname "${DIGEST_PATH}")"
  if [[ -z "${PREV_TAG}" ]]; then
    printf '前回リリースのタグが見つからないため、差分はありません。\n' > "${DIGEST_PATH}"
  else
    range="${PREV_TAG}..HEAD"
    {
      printf '# コミット\n'
      git log --no-merges --format='- %s' "${range}"
      printf '\n# 変更ファイル（統計）\n'
      git -c core.quotePath=false diff --stat "${range}"
      printf '\n# 差分抜粋（先頭%s行まで）\n' "${MAX_DIFF_LINES}"
      # sed (not head) consumes the whole stream, avoiding SIGPIPE under pipefail.
      git -c core.quotePath=false diff "${range}" | sed -n "1,${MAX_DIFF_LINES}p"
    } > "${DIGEST_PATH}"
  fi
fi

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "prev_tag=${PREV_TAG}"
    echo "body_path=${OUTPUT_PATH}"
    [[ -n "${DIGEST_PATH}" ]] && echo "digest_path=${DIGEST_PATH}"
  } >> "${GITHUB_OUTPUT}"
fi
