# Deployment guide

This guide takes you from a public OpenPGP key to a working Web Key Directory on Cloudflare Pages, deployed from GitHub Actions. Examples use `example.com`, a Pages project named `example-com-wkd`, and the `advanced` WKD method (`openpgpkey.example.com`).

How it fits together:

1. This action turns `keys/public-pgp.txt` into a static directory (`dist/`).
2. Wrangler uploads `dist/` to a Cloudflare Pages **Direct Upload** project.
3. A custom domain (`openpgpkey.example.com`) points at that project.

## 1. Prepare the public key

Export only the public part. Never use `--export-secret-keys`.

```bash
mkdir -p keys
gpg --armor --export-options export-clean --export YOUR_KEY_FINGERPRINT > keys/public-pgp.txt
head -1 keys/public-pgp.txt   # -----BEGIN PGP PUBLIC KEY BLOCK-----
```

The key needs at least one active UID in your domain. Add an encryption subkey if correspondents should be able to encrypt to you. The action aborts if it finds secret key material.

Check that the file is tracked by git (`git ls-files keys`). CI builds from the repository, not from your working tree.

## 2. Cloudflare setup

### 2.1 Create a Direct Upload project

Wrangler is Cloudflare's CLI. You only need it once, locally (Node.js 20 or newer):

```bash
npx wrangler@4 login
npx wrangler@4 whoami      # note the Account ID
npx wrangler@4 pages project create example-com-wkd --production-branch=main
npx wrangler@4 pages project list
```

- Create the project this way, or with **Upload your static files** in the dashboard. Do not choose *Connect to Git*: a Git project cannot be switched to Direct Upload later.
- Deployments with `--branch=main` go to production. Other branch names become previews. The production branch of a Direct Upload project cannot be changed in the dashboard.
- If the name is taken, Cloudflare appends random characters. Use the exact name shown by `pages project list`.

### 2.2 Create an API token

Use an **Account API token** (it does not depend on your user):

1. Dashboard, profile icon, **Settings**, **Account settings**, **Access management**, **Account API tokens**, **Create token**.
2. Choose **Custom token**, then add one permission: **Account / Cloudflare Pages / Edit**.
3. Limit the account resources to your account. Leave IP filtering empty (GitHub runners use changing IPs).
4. Optionally set an expiration and remember to rotate it.
5. Create the token and copy it immediately. It is shown only once.

Test it without writing it to your shell history:

```bash
read -rs CF_TOKEN; read -r CF_ACCOUNT
CLOUDFLARE_API_TOKEN="$CF_TOKEN" CLOUDFLARE_ACCOUNT_ID="$CF_ACCOUNT" npx wrangler@4 pages project list
unset CF_TOKEN CF_ACCOUNT
```

### 2.3 Custom domain

Project, **Custom domains**, **Set up a custom domain**, `openpgpkey.example.com`.

- If the zone is on Cloudflare, the DNS record is created for you.
- Otherwise add `CNAME openpgpkey -> example-com-wkd.pages.dev` at your DNS provider.
- Wait until the domain is *Active* and the TLS certificate is issued.

## 3. GitHub setup

Create an environment named `production` (Settings, Environments) and restrict it to the `main` branch. Add:

| Name | Kind | Value |
| :--- | :--- | :--- |
| `CLOUDFLARE_API_TOKEN` | Environment **secret** | the token from step 2.2 |
| `CLOUDFLARE_ACCOUNT_ID` | Environment **secret** | your Account ID |
| `CF_PAGES_PROJECT` | Environment **variable** | `example-com-wkd` |

`CF_PAGES_PROJECT` must be a **variable**, because the workflow reads it as `vars.CF_PAGES_PROJECT`. If you store it as a secret it evaluates to an empty string and Wrangler fails with `Missing Pages project name`.

With the GitHub CLI (it prompts for the secret values):

```bash
gh secret set CLOUDFLARE_API_TOKEN --env production
gh secret set CLOUDFLARE_ACCOUNT_ID --env production
gh variable set CF_PAGES_PROJECT --env production --body example-com-wkd
```

### Workflow

The recommended layout builds on every pull request and deploys only from `main`:

```yaml
name: Deploy WKD

on:
  push:
    branches: [main]
    paths: ["keys/**", ".github/workflows/deploy.yml"]
  pull_request:
    paths: ["keys/**", ".github/workflows/deploy.yml"]
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: kjjedrzejak/cloudflare-pages-wkd-action@v1
        with:
          domain: "example.com"
          key_file: "keys/public-pgp.txt"
      - uses: actions/upload-artifact@v7
        with:
          name: wkd-dist
          path: dist
          include-hidden-files: true   # .well-known is a hidden directory
          if-no-files-found: error

  deploy:
    needs: build
    if: github.event_name != 'pull_request'
    runs-on: ubuntu-latest
    environment: production
    steps:
      - uses: actions/download-artifact@v8
        with:
          name: wkd-dist
          path: dist
      - uses: cloudflare/wrangler-action@v4
        with:
          apiToken: ${{ secrets.CLOUDFLARE_API_TOKEN }}
          accountId: ${{ secrets.CLOUDFLARE_ACCOUNT_ID }}
          command: pages deploy dist --project-name=${{ vars.CF_PAGES_PROJECT }} --branch=main
```

Notes:

- `include-hidden-files: true` is required. Without it the artifact misses `.well-known`.
- If you use a single job, build and deploy in the same job and skip the artifact steps.
- Hardening: pin third-party actions to a full commit SHA (keep the version in a comment), set `wranglerVersion` on `wrangler-action`, and enable Dependabot for `github-actions` so the pins stay current.
- Do not make the `build` check required if the workflow uses `paths` filters: a pull request that does not touch those paths would wait for it forever.

## 4. First deployment and verification

Commit `keys/public-pgp.txt` and the workflow, open a pull request (the `build` job validates the key), then merge. Merging to `main` runs `deploy`.

Verify the live result:

```bash
H=<any hash printed by the build step>
BASE=https://openpgpkey.example.com/.well-known/openpgpkey/example.com

curl -sI "$BASE/policy"                  # 200, text/plain, access-control-allow-origin: *
curl -sI "$BASE/hu/$H"                   # 200, application/octet-stream, access-control-allow-origin: *
curl -sI "$BASE/hu/00000000000000000000000000000000" | head -1   # 404
```

End-to-end lookup in a clean GnuPG home:

```bash
TMP="$(mktemp -d)" && chmod 700 "$TMP"
gpg --homedir "$TMP" --locate-external-keys alice@example.com
gpg --homedir "$TMP" --list-keys --with-colons | grep '^uid'   # only the requested UID
rm -rf "$TMP"
```

In `fish`: `set TMP (mktemp -d); chmod 700 $TMP; ...; rm -rf $TMP`.

## 5. Local testing

Run the builder without GitHub Actions:

```bash
env WKD_DOMAIN="example.com" KEY_FILE="keys/public-pgp.txt" OUTPUT_DIR="/tmp/wkd-test" \
    ./scripts/build-wkd.sh
gpg --show-keys /tmp/wkd-test/.well-known/openpgpkey/example.com/hu/*
```

Optionally serve it with `npx wrangler@4 pages dev /tmp/wkd-test` and check headers with `curl -sI`. To deploy by hand:

```bash
npx wrangler@4 pages deploy /tmp/wkd-test --project-name=example-com-wkd --branch=main --commit-dirty=true
```

## 6. Renewing the key

When the key or its subkey nears expiry, extend it, re-export and push:

```bash
gpg --quick-set-expire <FINGERPRINT> 2y
gpg --quick-set-expire <FINGERPRINT> 2y '*'
gpg --armor --export-options export-clean --export <FINGERPRINT> > keys/public-pgp.txt
```

Pushing the new file to `main` redeploys the directory.

To be warned in time, add a scheduled workflow that fails when the earliest `pub` or `sub` expiry is closer than a threshold. GitHub then emails you about the failed run. It needs only `gpg --batch --show-keys --with-colons keys/public-pgp.txt` and the expiry field (7th, epoch seconds).

## 7. Troubleshooting

| Symptom | Likely cause |
| :--- | :--- |
| `Missing Pages project name` | `CF_PAGES_PROJECT` is empty: it was stored as a secret, has a typo, or lives in another environment. |
| `Public key file not found or empty` | The key is not committed, or `key_file` points to the wrong path. |
| `Unable to resolve action ... repository not found` | The action repository is private and not shared with the repository that calls it, or the tag does not exist. |
| Authentication error in the deploy step | Token lacks *Cloudflare Pages: Edit*, is expired, or the Account ID belongs to another account. |
| Project not found | The Pages project does not exist yet, or its name differs from `CF_PAGES_PROJECT`. |
| Deployment only appears as *Preview* | The `--branch` value differs from the project's production branch. |
| `.well-known` missing on the site | The artifact was uploaded without `include-hidden-files: true`. |
| Hash file served without CORS or `application/octet-stream` | The `_headers` file is missing or uses an old action version. Use `v1.0.1` or later. |
| `gpg --locate-external-keys` finds nothing | Check TLS and DNS for `openpgpkey.<domain>` first, then the response headers and the hash for the address. |

## Security notes

- Publish only public keys. The action refuses input that contains secret key material.
- Give the API token only *Cloudflare Pages: Edit* on one account, and store it as an environment secret limited to `main`.
- Each published key file contains only the UID that matches its hash. All addresses you list in the key are still discoverable by anyone who knows them, so publish only addresses you are comfortable exposing.
