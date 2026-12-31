# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - 2026-12-31

### Added

- Composite GitHub Action (`action.yml`) for building static OpenPGP Web Key Directory (WKD) structures ready for Cloudflare Pages deployment.
- Support for both `advanced` (`openpgpkey.<domain>`) and `direct` (`<domain>`) WKD lookup methods via `wkd_mode`.
- Per-hash UID isolation (`isolate_uids`) using GnuPG export filters so each binary WKD packet exposes only its matching email identity.
- Build-time safety checks in `scripts/build-wkd.sh` verifying binary output format, isolated UID count, and absence of secret key material.
- Automatic Cloudflare Pages `_headers` generation (`Content-Type: application/octet-stream`, `Access-Control-Allow-Origin: *`, cache headers) and optional empty `404.html` (`standalone_wkd`) to disable SPA fallback routing.

[Unreleased]: https://github.com/kjjedrzejak/cloudflare-pages-wkd-action/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/kjjedrzejak/cloudflare-pages-wkd-action/releases/tag/v1.0.0
