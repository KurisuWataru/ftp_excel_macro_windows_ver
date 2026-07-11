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

echo "PASS=${pass} FAIL=${fail}"
if [[ "${fail}" -ne 0 ]]; then
  exit 1
fi
echo "ALL_RELEASE_SHELL_TESTS_PASSED"
