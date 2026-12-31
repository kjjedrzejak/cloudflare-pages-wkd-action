#!/usr/bin/env bash
set -euo pipefail

WKD_DOMAIN="${WKD_DOMAIN:-}"
KEY_FILE="${KEY_FILE:-}"
WKD_MODE="${WKD_MODE:-advanced}"
OUTPUT_DIR="${OUTPUT_DIR:-dist}"
ISOLATE_UIDS="${ISOLATE_UIDS:-true}"
STANDALONE_WKD="${STANDALONE_WKD:-true}"

if [ -z "$WKD_DOMAIN" ]; then
  echo "::error::WKD_DOMAIN is not set."
  exit 1
fi

WKD_DOMAIN_LOWER="$(printf '%s' "$WKD_DOMAIN" | tr '[:upper:]' '[:lower:]')"

if ! [[ "$WKD_DOMAIN_LOWER" =~ ^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]]; then
  echo "::error::Invalid domain '${WKD_DOMAIN}'. Expected a plain DNS name such as example.com."
  exit 1
fi

if [ "$WKD_MODE" != "advanced" ] && [ "$WKD_MODE" != "direct" ]; then
  echo "::error::Unsupported wkd_mode '$WKD_MODE'. Use 'advanced' or 'direct'."
  exit 1
fi

if [ "$ISOLATE_UIDS" != "true" ] && [ "$ISOLATE_UIDS" != "false" ]; then
  echo "::error::Invalid isolate_uids '$ISOLATE_UIDS'. Use 'true' or 'false'."
  exit 1
fi

if [ "$STANDALONE_WKD" != "true" ] && [ "$STANDALONE_WKD" != "false" ]; then
  echo "::error::Invalid standalone_wkd '$STANDALONE_WKD'. Use 'true' or 'false'."
  exit 1
fi

if [ -z "$KEY_FILE" ] || [ ! -s "$KEY_FILE" ]; then
  echo "::error::Public key file not found or empty: ${KEY_FILE:-<unset>}"
  exit 1
fi

if ! command -v gpg > /dev/null 2>&1; then
  echo "::error::gpg (GnuPG 2.2+) is required but was not found in PATH."
  exit 1
fi

GPG_VERSION="$(gpg --version | head -n 1 | awk '{print $NF}')"
GPG_MAJOR="${GPG_VERSION%%.*}"
GPG_REST="${GPG_VERSION#*.}"
GPG_MINOR="${GPG_REST%%.*}"
if ! [[ "$GPG_MAJOR" =~ ^[0-9]+$ && "$GPG_MINOR" =~ ^[0-9]+$ ]] \
  || [ "$GPG_MAJOR" -lt 2 ] || { [ "$GPG_MAJOR" -eq 2 ] && [ "$GPG_MINOR" -lt 2 ]; }; then
  echo "::error::GnuPG 2.2 or newer is required (found: ${GPG_VERSION})."
  exit 1
fi

GNUPGHOME="$(mktemp -d)"
chmod 700 "$GNUPGHOME"
export GNUPGHOME
trap 'rm -rf "$GNUPGHOME"' EXIT

gpg --batch --quiet --import "$KEY_FILE"

SECRET_KEYS="$(gpg --batch --list-secret-keys --with-colons)"
if grep -q '^sec:' <<< "$SECRET_KEYS"; then
  echo "::error::Secret key material detected in $KEY_FILE! Aborting build."
  exit 1
fi

mkdir -p "$OUTPUT_DIR"

if [ "$STANDALONE_WKD" = "true" ] && [ ! -f "${OUTPUT_DIR}/404.html" ]; then
  : > "${OUTPUT_DIR}/404.html"
fi

if [ "$WKD_MODE" = "advanced" ]; then
  WKD_BASE="${OUTPUT_DIR}/.well-known/openpgpkey/${WKD_DOMAIN_LOWER}"
  HEADERS_PREFIX="/.well-known/openpgpkey/${WKD_DOMAIN_LOWER}"
else
  WKD_BASE="${OUTPUT_DIR}/.well-known/openpgpkey"
  HEADERS_PREFIX="/.well-known/openpgpkey"
fi

mkdir -p "${WKD_BASE}/hu"
: > "${WKD_BASE}/policy"

MAPPED_LIST="$(mktemp)"
LC_ALL=C gpg --batch --list-keys --with-wkd-hash | awk -v domain="$WKD_DOMAIN_LOWER" '
  /^(pub|sub|sec|ssb)/ { email = "" }
  /^uid/ {
    email = ""
    if ($0 !~ /\[ *(revoked|expired) *\]/ && match($0, /<[^>]+>/)) {
      email = substr($0, RSTART + 1, RLENGTH - 2)
    }
    next
  }
  email != "" && $0 ~ /^[[:space:]]+[a-z0-9]{32}@/ {
    line = $0
    sub(/^[[:space:]]+/, "", line)
    sub(/[[:space:]]+$/, "", line)
    split(line, parts, "@")
    if (tolower(parts[2]) == domain) {
      print email "\t" parts[1]
    }
    email = ""
  }
' > "$MAPPED_LIST"

if [ ! -s "$MAPPED_LIST" ]; then
  echo "::error::No active UIDs found for domain: ${WKD_DOMAIN_LOWER}"
  rm -f "$MAPPED_LIST"
  exit 1
fi

COUNT=0
while IFS=$'\t' read -r EMAIL WKD_HASH; do
  TARGET_FILE="${WKD_BASE}/hu/${WKD_HASH}"

  if [ "$ISOLATE_UIDS" = "true" ]; then
    gpg --batch --no-armor \
      --export-options export-clean \
      --export-filter "keep-uid=mbox=${EMAIL}" \
      --export "$EMAIL" > "$TARGET_FILE"
  else
    gpg --batch --no-armor \
      --export-options export-clean \
      --export "$EMAIL" > "$TARGET_FILE"
  fi

  if [ ! -s "$TARGET_FILE" ] || LC_ALL=C grep -aq -- "-----BEGIN PGP" "$TARGET_FILE"; then
    echo "::error::Invalid binary export for hash ${WKD_HASH}."
    exit 1
  fi

  UID_COUNT="$(gpg --batch --with-colons --show-keys "$TARGET_FILE" | grep -c '^uid:')"
  if [ "$ISOLATE_UIDS" = "true" ] && [ "$UID_COUNT" -ne 1 ]; then
    echo "::error::UID isolation failed for hash ${WKD_HASH} (UID count: ${UID_COUNT})."
    exit 1
  fi

  SIZE_BYTES="$(wc -c < "$TARGET_FILE")"
  echo "OK: ${WKD_MODE} -> hu/${WKD_HASH} (${SIZE_BYTES} B, UIDs: ${UID_COUNT})"
  COUNT=$((COUNT + 1))
done < "$MAPPED_LIST"
rm -f "$MAPPED_LIST"

HEADERS_FILE="${OUTPUT_DIR}/_headers"
touch "$HEADERS_FILE"

if ! grep -qF -- "${HEADERS_PREFIX}/hu/*" "$HEADERS_FILE"; then
  # Cloudflare Pages allows only one splat (*) per rule, so the domain is written literally.
  cat << EOF >> "$HEADERS_FILE"

${HEADERS_PREFIX}/hu/*
  Access-Control-Allow-Origin: *
  Content-Type: application/octet-stream
  Cache-Control: public, max-age=3600

${HEADERS_PREFIX}/policy
  Access-Control-Allow-Origin: *
  Content-Type: text/plain; charset=utf-8
EOF
fi

echo "Generated ${COUNT} WKD key file(s) for ${WKD_DOMAIN_LOWER} (${WKD_MODE} mode)."
