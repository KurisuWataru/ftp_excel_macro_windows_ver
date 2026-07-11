#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

TMP="$(mktemp -d "${ROOT}/.takt/.runtime/tmp/release-script-test.XXXXXX")"
cleanup() {
  rm -rf "${TMP}"
}
trap cleanup EXIT

pass=0
fail=0

assert_eq() {
  local label="$1"
  local expected="$2"
  local actual="$3"
  if [[ "${expected}" == "${actual}" ]]; then
    echo "OK: ${label}"
    pass=$((pass + 1))
  else
    echo "NG: ${label} expected='${expected}' actual='${actual}'" >&2
    fail=$((fail + 1))
  fi
}

assert_contains() {
  local label="$1"
  local needle="$2"
  local haystack="$3"
  if [[ "${haystack}" == *"${needle}"* ]]; then
    echo "OK: ${label}"
    pass=$((pass + 1))
  else
    echo "NG: ${label} missing '${needle}'" >&2
    fail=$((fail + 1))
  fi
}

# Metadata: Tokyo date after UTC previous-day evening
export RUNNER_TEMP="${TMP}"
export RELEASE_EPOCH_SECONDS=1773331200
meta="$(bash .github/scripts/resolve-release-metadata.sh)"
assert_contains "meta has date_tag" "date_tag=2026_03_13" "${meta}"
assert_contains "meta has title" "release_title=ver 2026_03_13" "${meta}"
assert_contains "meta has zip_name" "zip_name=release_2026_03_13.zip" "${meta}"
assert_contains "meta has assets_file" "assets_file=.github/release-assets.txt" "${meta}"
assert_contains "meta zip under runner temp" "zip_path=${TMP}/release_2026_03_13.zip" "${meta}"

# Metadata: Tokyo date before midnight
export RELEASE_EPOCH_SECONDS=1773327540
meta_before="$(bash .github/scripts/resolve-release-metadata.sh)"
assert_contains "meta before midnight date" "date_tag=2026_03_12" "${meta_before}"
assert_contains "meta before midnight title" "release_title=ver 2026_03_12" "${meta_before}"

# ZIP packaging with Japanese filename via production script
zip_path="${TMP}/release_pack.zip"
bash .github/scripts/create-release-zip.sh .github/release-assets.txt "${zip_path}"
entries="$(unzip -Z1 "${zip_path}")"
assert_contains "zip has ftp_func.ps1" "ftp_func.ps1" "${entries}"
assert_contains "zip has japanese xlsm" "FTPコマンド作成マクロ_windows版.xlsm" "${entries}"
assert_contains "zip has ip_check.ps1" "ip_check.ps1" "${entries}"
entry_count="$(printf '%s\n' "${entries}" | awk 'NF' | wc -l | tr -d ' ')"
assert_eq "zip entry count" "3" "${entry_count}"

# Missing asset fails
missing_list="${TMP}/missing-assets.txt"
printf '%s\n' 'ftp_func.ps1' 'missing-release-asset.ps1' > "${missing_list}"
if bash .github/scripts/create-release-zip.sh "${missing_list}" "${TMP}/missing.zip" 2>"${TMP}/missing.err"; then
  echo "NG: missing asset should fail" >&2
  fail=$((fail + 1))
else
  if grep -q 'Missing release asset: missing-release-asset.ps1' "${TMP}/missing.err"; then
    echo "OK: missing asset fails"
    pass=$((pass + 1))
  else
    echo "NG: missing asset error message" >&2
    cat "${TMP}/missing.err" >&2
    fail=$((fail + 1))
  fi
fi

# Release body: Japanese summary from commit diff since the previous tag.
BODY_SCRIPT="${ROOT}/.github/scripts/generate-release-body.sh"
git_c() {
  git -C "${GITREPO}" -c user.email=test@example.com -c user.name='Release Test' "$@"
}

# Case 1: previous tag exists with new commits + a Japanese file name.
GITREPO="${TMP}/repo-diff"
mkdir -p "${GITREPO}"
git_c init -q
: > "${GITREPO}/base.txt"
git_c add base.txt
git_c commit -q -m '初期コミット'
git_c tag 2026_03_10
: > "${GITREPO}/ftp_func.ps1"
git_c add ftp_func.ps1
git_c commit -q -m 'fix: FTP接続を修正'
: > "${GITREPO}/FTPコマンド作成マクロ_windows版.xlsm"
git_c add 'FTPコマンド作成マクロ_windows版.xlsm'
git_c commit -q -m 'feat: マクロを追加'
diff_body="${TMP}/body-diff.md"
( cd "${GITREPO}" && bash "${BODY_SCRIPT}" 2026_03_13 "${diff_body}" )
diff_out="$(cat "${diff_body}")"
assert_contains "body has changes heading" "## 改修内容" "${diff_out}"
assert_contains "body has files heading" "## 変更ファイル" "${diff_out}"
assert_contains "body lists ftp commit" "- fix: FTP接続を修正" "${diff_out}"
assert_contains "body lists macro commit" "- feat: マクロを追加" "${diff_out}"
assert_contains "body lists changed ps1" "- \`ftp_func.ps1\`" "${diff_out}"
assert_contains "body lists japanese file" "- \`FTPコマンド作成マクロ_windows版.xlsm\`" "${diff_out}"

# Case 2: no previous tag -> explicit reason, not an empty summary.
GITREPO="${TMP}/repo-notag"
mkdir -p "${GITREPO}"
git_c init -q
: > "${GITREPO}/only.txt"
git_c add only.txt
git_c commit -q -m '唯一のコミット'
notag_body="${TMP}/body-notag.md"
( cd "${GITREPO}" && bash "${BODY_SCRIPT}" 2026_03_13 "${notag_body}" )
notag_out="$(cat "${notag_body}")"
assert_contains "no-tag reason shown" "前回リリースのタグが見つからないため" "${notag_out}"

# Case 3: previous tag but no new commits -> "no changes" reason.
GITREPO="${TMP}/repo-nodiff"
mkdir -p "${GITREPO}"
git_c init -q
: > "${GITREPO}/base.txt"
git_c add base.txt
git_c commit -q -m '初期コミット'
git_c tag 2026_03_10
nodiff_body="${TMP}/body-nodiff.md"
( cd "${GITREPO}" && bash "${BODY_SCRIPT}" 2026_03_13 "${nodiff_body}" )
nodiff_out="$(cat "${nodiff_body}")"
assert_contains "no-diff reason shown" "変更点はありません" "${nodiff_out}"

# Case 4: AI digest is emitted from the same range for the AI overview step.
GITREPO="${TMP}/repo-digest"
mkdir -p "${GITREPO}"
git_c init -q
: > "${GITREPO}/base.txt"
git_c add base.txt
git_c commit -q -m '初期コミット'
git_c tag 2026_03_10
printf 'line1\nline2\n' > "${GITREPO}/ftp_func.ps1"
git_c add ftp_func.ps1
git_c commit -q -m 'fix: FTP接続を修正'
digest_body="${TMP}/body-digest.md"
digest_file="${TMP}/digest.txt"
( cd "${GITREPO}" && bash "${BODY_SCRIPT}" 2026_03_13 "${digest_body}" "${digest_file}" )
digest_out="$(cat "${digest_file}")"
assert_contains "digest has commit section" "# コミット" "${digest_out}"
assert_contains "digest lists commit subject" "- fix: FTP接続を修正" "${digest_out}"
assert_contains "digest has diffstat section" "# 変更ファイル（統計）" "${digest_out}"
assert_contains "digest has diff excerpt" "# 差分抜粋" "${digest_out}"
assert_contains "digest includes file name" "ftp_func.ps1" "${digest_out}"

# merge-ai-summary.sh: additive AI overview with deterministic fallback.
MERGE_SCRIPT="${ROOT}/.github/scripts/merge-ai-summary.sh"
make_body() {
  printf '## 改修内容\n\n- fix: FTP接続を修正\n\n## 変更ファイル\n\n- `ftp_func.ps1`\n' > "$1"
}

# Valid Japanese overview -> prepended above the deterministic body.
mbody="${TMP}/merge-valid.md"
make_body "${mbody}"
AI_OK=true AI_TEXT='今回の変更ではFTP接続の不具合を修正しました。' bash "${MERGE_SCRIPT}" "${mbody}"
merged="$(cat "${mbody}")"
assert_contains "merged has overview heading" "## 概要" "${merged}"
assert_contains "merged has ai text" "FTP接続の不具合を修正" "${merged}"
assert_contains "merged keeps deterministic body" "## 改修内容" "${merged}"
overview_first="$(head -n1 "${mbody}")"
assert_eq "overview is first" "## 概要" "${overview_first}"
heading_count="$(grep -c '^## 概要$' "${mbody}")"
assert_eq "single overview heading" "1" "${heading_count}"

# AI step failed -> body unchanged (no overview).
mbody="${TMP}/merge-failed.md"
make_body "${mbody}"
AI_OK=false AI_TEXT='この概要は使われないはずです。' bash "${MERGE_SCRIPT}" "${mbody}"
assert_eq "failed ai keeps first heading" "## 改修内容" "$(head -n1 "${mbody}")"

# Empty AI output -> body unchanged.
mbody="${TMP}/merge-empty.md"
make_body "${mbody}"
AI_OK=true AI_TEXT='' bash "${MERGE_SCRIPT}" "${mbody}"
assert_eq "empty ai keeps first heading" "## 改修内容" "$(head -n1 "${mbody}")"

# Non-Japanese output -> rejected, body unchanged.
mbody="${TMP}/merge-english.md"
make_body "${mbody}"
AI_OK=true AI_TEXT='This release fixes the FTP connection bug and updates files.' bash "${MERGE_SCRIPT}" "${mbody}"
assert_eq "english ai keeps first heading" "## 改修内容" "$(head -n1 "${mbody}")"

# Model added its own "## 概要" heading -> not duplicated.
mbody="${TMP}/merge-heading.md"
make_body "${mbody}"
AI_OK=true AI_TEXT='## 概要
今回の変更ではFTP接続の不具合を修正しました。' bash "${MERGE_SCRIPT}" "${mbody}"
assert_eq "dedup overview heading" "1" "$(grep -c '^## 概要$' "${mbody}")"

echo "PASS=${pass} FAIL=${fail}"
if [[ "${fail}" -ne 0 ]]; then
  exit 1
fi
echo "ALL_RELEASE_SHELL_TESTS_PASSED"
