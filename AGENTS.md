This is a Blood package (`package.blood` + `.blood` files).
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test` after edits (both auto-sync disk).

## Release workflow (agent playbook)

This section is instructions for agents only. It is not part of the CI
workflows themselves (`.github/workflows/`).

- **Branches:** all work happens on `dev`. `main` is locked by the user
  (GitHub branch protection: PRs + green CI required) — never commit or
  push directly to `main`. Remote: `origin` =
  `git@github.com:naet001/verba.git`.
- **Commits:** small, one concern per commit. Suggested order for a typical
  change: code, fix, docs, chore. Mention the commit when reporting.
- **Before pushing `dev`:** run `blood check`, `blood test`, and
  `blood build -o ./verba`; add a `CHANGELOG.md` entry under
  `## [Unreleased]` for user-visible changes.
- **Releases are triggered only by merging `dev` → `main`** (when the user
  instructs it). That push runs `.github/workflows/release.yml`, builds
  Linux x86_64 (ubuntu-22.04, pinned Blood 0.0.23), and updates the rolling
  `latest` GitHub Release (`verba-linux-x86_64.tar.gz` + `SHA256SUMS.txt`),
  which `scripts/install.sh` downloads.
- **After a merge to `main`:** watch the CI and Release workflow runs and
  report their status to the user. Do not edit the published release
  assets by hand; a fix means a new commit on `dev`, merged again.
- **Version bumps:** only when the user asks. Bump `version` in
  `package.blood`, rename the `CHANGELOG.md` Unreleased section to the
  version heading with the date, all in the same change on `dev`.
