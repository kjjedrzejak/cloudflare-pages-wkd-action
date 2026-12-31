#!/usr/bin/env bash
# Functional tests for scripts/build-wkd.sh using throwaway keys.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="${ROOT}/scripts/build-wkd.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

FAILS=0
pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1"; FAILS=$((FAILS + 1)); }

# Build a keyring with 2 UIDs in example.com and 1 in other.org.
GEN="${WORK}/gen"
mkdir -m 700 "$GEN"
GNUPGHOME="$GEN" gpg --batch --quiet --passphrase '' --quick-generate-key "Alice <alice@example.com>" ed25519 cert never
FPR="$(GNUPGHOME="$GEN" gpg --batch --with-colons --list-keys | awk -F: '/^fpr/ {print $10; exit}')"
GNUPGHOME="$GEN" gpg --batch --quiet --passphrase '' --quick-add-uid "$FPR" "Bob <bob@example.com>"
GNUPGHOME="$GEN" gpg --batch --quiet --passphrase '' --quick-add-uid "$FPR" "Eve <eve@other.org>"
GNUPGHOME="$GEN" gpg --batch --quiet --passphrase '' --quick-add-key "$FPR" cv25519 encr never
GNUPGHOME="$GEN" gpg --batch --armor --export "$FPR" > "${WORK}/public.asc"
GNUPGHOME="$GEN" gpg --batch --armor --export-secret-keys --passphrase '' --pinentry-mode loopback "$FPR" > "${WORK}/secret.asc"

run() { # name, expected rc, env assignments...
  local name="$1" want="$2"
  shift 2
  local rc=0
  env "$@" bash "$SCRIPT" > "${WORK}/last.log" 2>&1 || rc=$?
  if [ "$rc" -eq "$want" ]; then pass "$name"; else fail "$name (rc=$rc, expected $want)"; cat "${WORK}/last.log"; fi
}

# 1. advanced mode
OUT="${WORK}/adv"
run "advanced mode succeeds" 0 WKD_DOMAIN=Example.com KEY_FILE="${WORK}/public.asc" OUTPUT_DIR="$OUT"
[ "$(find "$OUT/.well-known/openpgpkey/example.com/hu" -type f | wc -l)" -eq 2 ] && pass "advanced: 2 hash files" || fail "advanced: 2 hash files"
[ -f "$OUT/.well-known/openpgpkey/example.com/policy" ] && pass "advanced: policy exists" || fail "advanced: policy exists"
[ -f "$OUT/404.html" ] && pass "advanced: 404.html exists" || fail "advanced: 404.html exists"
for f in "$OUT"/.well-known/openpgpkey/example.com/hu/*; do
  n="$(gpg --batch --with-colons --show-keys "$f" | grep -c '^uid:')"
  [ "$n" -eq 1 ] && pass "advanced: $(basename "$f") has 1 UID" || fail "advanced: $(basename "$f") has $n UIDs"
done
if grep -E '^/.*\*.*\*' "$OUT/_headers" > /dev/null; then fail "_headers has a rule with more than one splat"; else pass "_headers has one splat per rule"; fi
grep -qxF '/.well-known/openpgpkey/example.com/hu/*' "$OUT/_headers" && pass "_headers advanced hu rule" || fail "_headers advanced hu rule"

# 2. direct mode
OUT="${WORK}/direct"
run "direct mode succeeds" 0 WKD_DOMAIN=example.com KEY_FILE="${WORK}/public.asc" OUTPUT_DIR="$OUT" WKD_MODE=direct
[ "$(find "$OUT/.well-known/openpgpkey/hu" -type f | wc -l)" -eq 2 ] && pass "direct: 2 hash files" || fail "direct: 2 hash files"
grep -qxF '/.well-known/openpgpkey/hu/*' "$OUT/_headers" && pass "_headers direct hu rule" || fail "_headers direct hu rule"

# 3. standalone_wkd=false and idempotent _headers
OUT="${WORK}/nostandalone"
run "standalone_wkd=false succeeds" 0 WKD_DOMAIN=example.com KEY_FILE="${WORK}/public.asc" OUTPUT_DIR="$OUT" STANDALONE_WKD=false
[ ! -e "$OUT/404.html" ] && pass "no 404.html when standalone_wkd=false" || fail "no 404.html when standalone_wkd=false"
run "second run succeeds" 0 WKD_DOMAIN=example.com KEY_FILE="${WORK}/public.asc" OUTPUT_DIR="$OUT" STANDALONE_WKD=false
[ "$(grep -cxF '/.well-known/openpgpkey/example.com/hu/*' "$OUT/_headers")" -eq 1 ] && pass "_headers not duplicated" || fail "_headers not duplicated"

# 4. negative cases
run "unknown domain fails" 1 WKD_DOMAIN=nomatch.test KEY_FILE="${WORK}/public.asc" OUTPUT_DIR="${WORK}/neg1"
run "path traversal domain rejected" 1 WKD_DOMAIN='../../x' KEY_FILE="${WORK}/public.asc" OUTPUT_DIR="${WORK}/neg2"
[ ! -e "${WORK}/neg2" ] && pass "traversal domain created no output" || fail "traversal domain created no output"
run "invalid wkd_mode rejected" 1 WKD_DOMAIN=example.com KEY_FILE="${WORK}/public.asc" OUTPUT_DIR="${WORK}/neg3" WKD_MODE=bogus
run "invalid isolate_uids rejected" 1 WKD_DOMAIN=example.com KEY_FILE="${WORK}/public.asc" OUTPUT_DIR="${WORK}/neg4" ISOLATE_UIDS=yes
run "invalid standalone_wkd rejected" 1 WKD_DOMAIN=example.com KEY_FILE="${WORK}/public.asc" OUTPUT_DIR="${WORK}/neg5" STANDALONE_WKD=1
: > "${WORK}/empty.asc"
run "empty key file rejected" 1 WKD_DOMAIN=example.com KEY_FILE="${WORK}/empty.asc" OUTPUT_DIR="${WORK}/neg6"
run "secret key rejected" 1 WKD_DOMAIN=example.com KEY_FILE="${WORK}/secret.asc" OUTPUT_DIR="${WORK}/neg7"

if [ "$FAILS" -ne 0 ]; then
  echo "${FAILS} test(s) failed."
  exit 1
fi
echo "All tests passed."
