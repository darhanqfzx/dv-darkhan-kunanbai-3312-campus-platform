#!/usr/bin/env bash
# Password policy gate for variant dv-darkhan-kunanbai-3312
# (password_min_length=12, password_require_symbol=yes).
# Calls POST /api/admin/check-password with weak and strong examples and
# fails if a weak one is accepted or a strong one is rejected.
#
# Usage: scripts/check-password-policy.sh [BASE_URL]   (default http://127.0.0.1:8000)
set -euo pipefail

BASE_URL="${1:-http://127.0.0.1:8000}"
EXPECTED_MIN_LENGTH=12
EXPECTED_REQUIRE_SYMBOL=true

# weak: too short / no symbol / no upper / no digit / common
WEAK=("Sh0rt!aB" "NoSymbolPassw0rd" "lowercase-only-1!" "NoDigitsHere!!xx" "password123")
# strong: >= 12 chars, upper, lower, digit, symbol
STRONG=("Parking-Permit-2026!" "Zone#B4-Resident-Pass")

check() { # $1 password -> prints the JSON answer
  curl -fsS -X POST "$BASE_URL/api/admin/check-password" \
    -H 'content-type: application/json' \
    -d "$(printf '{"password":"%s"}' "$1")"
}

fail=0
first=$(check "${STRONG[0]}")
min_len=$(printf '%s' "$first" | python3 -c 'import json,sys; print(json.load(sys.stdin)["min_length"])')
req_sym=$(printf '%s' "$first" | python3 -c 'import json,sys; print(str(json.load(sys.stdin)["require_symbol"]).lower())')
if [[ "$min_len" != "$EXPECTED_MIN_LENGTH" || "$req_sym" != "$EXPECTED_REQUIRE_SYMBOL" ]]; then
  echo "FAIL policy is min_length=$min_len require_symbol=$req_sym, expected $EXPECTED_MIN_LENGTH/$EXPECTED_REQUIRE_SYMBOL"
  fail=1
fi

for pw in "${WEAK[@]}"; do
  ok=$(check "$pw" | python3 -c 'import json,sys; print(json.load(sys.stdin)["ok"])')
  if [[ "$ok" == "True" ]]; then echo "FAIL weak password accepted: ${pw:0:3}***"; fail=1
  else echo "ok   weak rejected:    ${pw:0:3}***"; fi
done
for pw in "${STRONG[@]}"; do
  ok=$(check "$pw" | python3 -c 'import json,sys; print(json.load(sys.stdin)["ok"])')
  if [[ "$ok" != "True" ]]; then echo "FAIL strong password rejected: ${pw:0:3}***"; fail=1
  else echo "ok   strong accepted:  ${pw:0:3}***"; fi
done

if [[ $fail -ne 0 ]]; then echo "password policy gate FAILED"; exit 1; fi
echo "password policy gate passed (min $EXPECTED_MIN_LENGTH, symbol required)"
