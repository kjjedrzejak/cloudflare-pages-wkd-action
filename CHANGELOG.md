# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `docs/deployment.md`: end-to-end deployment guide (Cloudflare project, API token, GitHub environment, workflow, verification, key renewal, troubleshooting).
- `ROADMAP.md`: planned work and the assessment of Wrangler, `cf` and Workers Static Assets for deployment.

### Changed

- README shortened to an overview, quick start and reference; setup, local testing and verification moved to the deployment guide.
- README example uses `cloudflare/wrangler-action@v4`.

## [1.0.1] - 2026-12-31

### Fixed

- `_headers` rules for hash files and `policy` no longer use two splats (`*`) in one URL pattern, which Cloudflare Pages does not support. Rules are now generated for the selected `wkd_mode` with the domain written literally.
- README: removed broken nested markdown links from the output tree and the `gpg --show-keys` example.

### Added

- Input validation for `domain` (plain DNS name, prevents path traversal), `isolate_uids` and `standalone_wkd`; all inputs are checked before any file is written.
- GnuPG presence and version (2.2+) check.
- Functional test suite (`tests/run-tests.sh`) and a CI `test` job running it together with `shellcheck`.
- README: `paths` filter in the deploy workflow example and a Development section.

## [1.0.0] - 2026-12-31

### Added

- Composite GitHub Action (`action.yml`) for building static OpenPGP Web Key Directory (WKD) structures ready for Cloudflare Pages deployment.
- Support for both `advanced` (`openpgpkey.<domain>`) and `direct` (`<domain>`) WKD lookup methods via `wkd_mode`.
- Per-hash UID isolation (`isolate_uids`) using GnuPG export filters so each binary WKD packet exposes only its matching email identity.
- Build-time safety checks in `scripts/build-wkd.sh` verifying binary output format, isolated UID count, and absence of secret key material.
- Automatic Cloudflare Pages `_headers` generation (`Content-Type: application/octet-stream`, `Access-Control-Allow-Origin: *`, cache headers) and optional empty `404.html` (`standalone_wkd`) to disable SPA fallback routing.

[Unreleased]: https://github.com/kjjedrzejak/cloudflare-pages-wkd-action/compare/v1.0.1...HEAD
[1.0.1]: https://github.com/kjjedrzejak/cloudflare-pages-wkd-action/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/kjjedrzejak/cloudflare-pages-wkd-action/releases/tag/v1.0.0
