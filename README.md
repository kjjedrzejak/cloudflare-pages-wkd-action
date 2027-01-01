# OpenPGP WKD Builder for Cloudflare Pages

[![CI](https://github.com/kjjedrzejak/cloudflare-pages-wkd-action/actions/workflows/ci.yaml/badge.svg?branch=main)](https://github.com/kjjedrzejak/cloudflare-pages-wkd-action/actions/workflows/ci.yaml)

A composite GitHub Action that builds a static [OpenPGP Web Key Directory (WKD)](https://datatracker.ietf.org/doc/html/draft-koch-openpgp-webkey-service) from a public key, ready to deploy on **Cloudflare Pages**. It is meant for setups where several mail aliases share one primary key and you do not want every published key file to list all of them.

## Features

- **`advanced` and `direct` WKD modes** (`openpgpkey.<domain>` or the root domain).
- **Per-hash UID isolation:** each hash file contains only the UID that matches it.
- **Build-time checks:** runs in a throwaway `GNUPGHOME`, aborts on secret key material, verifies binary output and the UID count, validates inputs, and requires GnuPG 2.2 or newer.
- **Cloudflare Pages assets:** writes `_headers` (CORS, `application/octet-stream`, cache) and an optional empty `404.html`.

## Quick start

Requires a Linux runner with `gpg` 2.2+ (`ubuntu-latest` works) and a tracked public key file. Set up the Cloudflare Pages project, API token and GitHub secrets first, as described in the [deployment guide](./docs/deployment.md).

```yaml
name: Deploy WKD

on:
  push:
    branches: [main]
    paths: ["keys/**", ".github/workflows/deploy.yaml"]
  workflow_dispatch:

permissions:
  contents: read

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7

      - uses: kjjedrzejak/cloudflare-pages-wkd-action@v1
        with:
          domain: "example.com"
          key_file: "keys/public-pgp.txt"

      - uses: cloudflare/wrangler-action@v4
        with:
          apiToken: ${{ secrets.CLOUDFLARE_API_TOKEN }}
          accountId: ${{ secrets.CLOUDFLARE_ACCOUNT_ID }}
          command: pages deploy dist --project-name=${{ vars.CF_PAGES_PROJECT }} --branch=main
```

Use an exact tag such as `@v1.0.1` instead of `@v1` if you want fully reproducible builds. The guide also shows a two-job layout that only builds on pull requests.

## Inputs

| Input | Required | Default | Description |
| :--- | :---: | :---: | :--- |
| `domain` | **Yes** | — | Mail domain (lowercased, a plain DNS name such as `example.com`). |
| `key_file` | No | `keys/public-pgp.txt` | Public OpenPGP key file, ASCII-armored or binary. |
| `wkd_mode` | No | `advanced` | `advanced` (`openpgpkey.<domain>`) or `direct` (`<domain>`). |
| `output_dir` | No | `dist` | Directory for the generated assets, `_headers` and `404.html`. |
| `isolate_uids` | No | `true` | Keep only the matching UID in each hash file (`true` or `false`). |
| `standalone_wkd` | No | `true` | Create an empty `404.html` so Pages does not use SPA fallback. Set `false` when merging into an existing site. |

## Output

In `advanced` mode the action produces (`direct` mode omits the domain directory):

```text
dist/
├── 404.html
├── _headers
└── .well-known/openpgpkey/example.com/
    ├── policy
    └── hu/<32-char-zbase32-hash>
```

## Documentation

- [Deployment guide](./docs/deployment.md): Cloudflare and GitHub setup, verification, key renewal, troubleshooting.
- [Roadmap](./ROADMAP.md): planned work and the Wrangler, `cf` and Workers migration assessment.
- [Changelog](./CHANGELOG.md).

## Development

```bash
shellcheck scripts/build-wkd.sh tests/run-tests.sh
bash tests/run-tests.sh
```

The tests need `gpg`. `shellcheck` is optional locally and runs in CI.

## Versioning and license

[Semantic Versioning 2.0.0](https://semver.org/). Released under the [MIT License](./LICENSE).
