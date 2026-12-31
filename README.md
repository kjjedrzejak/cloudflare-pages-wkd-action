# OpenPGP WKD Builder for Cloudflare Pages

[![CI](https://github.com/kjjedrzejak/cloudflare-pages-wkd-action/actions/workflows/ci.yaml/badge.svg?branch=main)](https://github.com/kjjedrzejak/cloudflare-pages-wkd-action/actions/workflows/ci.yaml)

A composite GitHub Action that generates static [OpenPGP Web Key Directory (WKD)](https://datatracker.ietf.org/doc/html/draft-koch-openpgp-webkey-service) structures from a public keyring, ready for zero-runtime deployment on **Cloudflare Pages**.

Designed for privacy-conscious mail setups where multiple aliases share a single OpenPGP primary key without exposing the full list of email identities in every published key packet.

## Key Features

- **Advanced & Direct WKD Modes:** Generates directory trees for dedicated `openpgpkey.<domain>` subdomains (`advanced`, default) or root domains (`direct`).
- **Per-Hash UID Isolation:** Uses GnuPG export filters (`keep-uid=mbox=...`) so each 32-character Z-Base-32 hash file contains only its matching email UID rather than leaking sibling aliases.
- **Build-Time Safety Guards:**
  - Runs inside an ephemeral, isolated `GNUPGHOME` cleaned up on exit.
  - Aborts immediately if secret key material (`sec`) is detected in the input file.
  - Verifies binary OpenPGP output (rejecting accidental ASCII-armored exports) and validates the expected UID count per file.
  - Suppresses GnuPG import logs (`--quiet`) so primary UIDs are not printed in CI logs.
- **Cloudflare Pages Native Assets:** Appends required CORS (`Access-Control-Allow-Origin: *`) and `Content-Type: application/octet-stream` rules to `_headers` and optionally creates an empty `404.html` to disable SPA fallback routing on standalone WKD projects.

## Prerequisites

- A Linux GitHub Actions runner (`ubuntu-latest`) with `bash`, `gpg` (GnuPG 2.2+), and `awk` preinstalled. The script exits with an error if GnuPG is older than 2.2.
- An exported public OpenPGP key containing at least one active UID matching the target domain (and an encryption-capable subkey if correspondents are expected to encrypt mail).

## Quick Start

### Standalone WKD Subdomain (`advanced` mode)

Deploy WKD to a dedicated Cloudflare Pages project attached to `openpgpkey.example.com`:

```yaml
name: Deploy OpenPGP WKD

on:
  push:
    branches:
      - main
    paths:
      - "keys/**"
      - ".github/workflows/deploy.yaml"
  workflow_dispatch:

permissions:
  contents: read

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Build isolated WKD structure
        uses: kjjedrzejak/cloudflare-pages-wkd-action@v1
        with:
          domain: "example.com"
          key_file: "keys/public-pgp.txt"
          wkd_mode: "advanced"
          output_dir: "dist"
          isolate_uids: "true"
          standalone_wkd: "true"

      - name: Deploy to Cloudflare Pages
        uses: cloudflare/wrangler-action@v3
        with:
          apiToken: ${{ secrets.CLOUDFLARE_API_TOKEN }}
          accountId: ${{ secrets.CLOUDFLARE_ACCOUNT_ID }}
          command: pages deploy dist --project-name=${{ vars.CF_PAGES_PROJECT }} --branch=main
```

> **Tip:** For strict reproducibility in production repositories, you can pin an exact Semantic Versioning tag (for example `@v1.0.1`) instead of the floating major tag `@v1`.

## Inputs

| Input | Required | Default | Description |
| :--- | :---: | :---: | :--- |
| `domain` | **Yes** | — | Target mail domain for WKD generation (normalized to lowercase, e.g. `example.com`). |
| `key_file` | No | `keys/public-pgp.txt` | Path to the ASCII-armored or binary public OpenPGP keyring file. |
| `wkd_mode` | No | `advanced` | WKD lookup method: `advanced` (`openpgpkey.<domain>`) or `direct` (`<domain>`). |
| `output_dir` | No | `dist` | Target directory where generated WKD assets, `_headers`, and `404.html` are written. |
| `isolate_uids` | No | `true` | Strip non-matching UIDs from each exported WKD hash packet (`true` or `false`). |
| `standalone_wkd` | No | `true` | Create an empty `404.html` in `output_dir` to disable Cloudflare Pages SPA fallback (`true` or `false`). Set to `false` when merging into an existing website build. |

## Generated Output Structure

In `advanced` mode with `standalone_wkd: "true"`, the action produces:

```text
dist/
├── 404.html
├── _headers
└── .well-known/
    └── openpgpkey/
        └── example.com/
            ├── policy
            └── hu/
                ├── <32-char-zbase32-hash-1>
                └── <32-char-zbase32-hash-2>
```

In `direct` mode, the domain directory segment is omitted (`dist/.well-known/openpgpkey/hu/<hash>`).

## Preparing the Public Key File

Export a clean ASCII-armored public key locally (do **not** use `--export-secret-keys`):

```bash
mkdir -p keys
gpg --armor --export-options export-clean --export YOUR_KEY_FINGERPRINT > keys/public-pgp.txt
```

## Development

Run the functional test suite (requires `gpg`; `shellcheck` is optional locally):

```bash
shellcheck scripts/build-wkd.sh tests/run-tests.sh
bash tests/run-tests.sh
```

## Local Testing

You can run the underlying builder script directly on a local machine before pushing changes:

```bash
env WKD_DOMAIN="example.com" \
    KEY_FILE="keys/public-pgp.txt" \
    WKD_MODE="advanced" \
    OUTPUT_DIR="/tmp/wkd-test" \
    ISOLATE_UIDS="true" \
    STANDALONE_WKD="true" \
    ./scripts/build-wkd.sh
```

Inspect the exported binary packets to verify UID isolation:

```bash
gpg --show-keys /tmp/wkd-test/.well-known/openpgpkey/example.com/hu/*
rm -rf /tmp/wkd-test
```

## Post-Deployment Verification

Once your Cloudflare Pages project is live and its custom domain (`openpgpkey.example.com`) has an active TLS certificate, verify headers, `404` behavior for unknown addresses, and end-to-end client discovery:

```bash
# 1. Check policy file headers and CORS
curl -sI https://openpgpkey.example.com/.well-known/openpgpkey/example.com/policy

# 2. Confirm HTTP 404 for non-existent WKD hashes
curl -sI https://openpgpkey.example.com/.well-known/openpgpkey/example.com/hu/00000000000000000000000000000000

# 3. Test live WKD lookup in a clean temporary GnuPG home
TMP_GPG="$(mktemp -d)" && chmod 700 "$TMP_GPG"
gpg --homedir "$TMP_GPG" --locate-external-keys alice@example.com
rm -rf "$TMP_GPG"
```

## Versioning

This project follows [Semantic Versioning 2.0.0](https://semver.org/) and documents notable changes in [CHANGELOG.md](./CHANGELOG.md).

## License

Released under the [MIT License](./LICENSE).
