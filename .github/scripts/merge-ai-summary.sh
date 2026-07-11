#!/usr/bin/env bash
set -euo pipefail

# Best-effort merge of the AI-generated Japanese overview into the release body.
# The AI overview is purely additive: on any doubt (AI step failed, empty/short
# output, or output that is not Japanese) this leaves the deterministic body
# untouched, so the release never regresses below the deterministic summary.
#
# Inputs:
#   $1        path to the deterministic body file (modified in place if AI is used)
#   AI_OK     "true" only when the ai-inference step succeeded
#   AI_TEXT   the model response
#
# The AI response is treated strictly as data (never evaluated), so untrusted
# model output cannot inject shell commands.
#
# usage: AI_OK=... AI_TEXT=... merge-ai-summary.sh <body_path>

BODY_PATH="${1:?body path is required}"
AI_OK="${AI_OK:-false}"
AI_TEXT="${AI_TEXT:-}"
MIN_LEN=12

keep_deterministic() {
  # Leave the deterministic body in place and exit successfully.
  exit 0
}

[[ "${AI_OK}" == "true" ]] || keep_deterministic

# Trim surrounding whitespace and drop a leading "概要" heading the model may add.
summary="$(printf '%s' "${AI_TEXT}" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
summary="$(printf '%s\n' "${summary}" | sed -E '1{/^#{0,6}[[:space:]]*概要[[:space:]]*$/d}')"
summary="$(printf '%s' "${summary}" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"

# Reject empty / too-short output.
[[ "${#summary}" -ge "${MIN_LEN}" ]] || keep_deterministic

# Language check: require Japanese kana (hiragana U+3040-309F / katakana
# U+30A0-30FF). English- or Chinese-only output has no kana and is rejected in
# favour of the fallback.
if ! printf '%s' "${summary}" \
  | python3 -c "import sys; t=sys.stdin.buffer.read().decode('utf-8','ignore'); sys.exit(0 if any('぀' <= c <= 'ヿ' for c in t) else 1)" 2>/dev/null; then
  keep_deterministic
fi

# Prepend the AI overview above the deterministic body.
tmp="$(mktemp)"
{
  printf '## 概要\n\n'
  printf '%s\n\n' "${summary}"
  cat "${BODY_PATH}"
} > "${tmp}"
mv "${tmp}" "${BODY_PATH}"
