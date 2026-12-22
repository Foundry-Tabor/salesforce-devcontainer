# Development

## Checks

`scripts/check.sh` runs every check that applies to this repo; `scripts/check.sh NAME` runs one. Where the repository has CI it runs the same script, one check per job, and the pre-push hook runs the ones that fit the files being pushed (in a Salesforce project, Husky runs lint-staged before each commit and all of them before each push).

| Check | What it runs |
|---|---|
| workflows | jactionlint and zizmor on `.github/` |
| shell | shellcheck and shfmt on every `.sh` |
| toml | taplo |
| markdown | rumdl |
| web | Biome, when there's a `biome.json` |
| swift | swift-format and SwiftLint, when there's a `.swiftlint.yml` |
| rust | rustfmt, Clippy, rustdoc and the tests, when there's a `Cargo.toml` |
| licenses | cargo-deny, when there's a `Cargo.toml` |
| salesforce | Prettier, ESLint on the components, the SLDS linter (fails on errors, lists warnings) and the LWC Jest tests, with the versions in `package-lock.json`, when there's an `sfdx-project.json` |
| tests | `scripts/test.sh`, the project's own tests, when it exists |

`check.sh` puts the tools pinned in `mise.toml` on PATH itself, so it runs the same from a terminal, the hook or a Git app. The script is shared with Foundry Tabor's generic project stack, so the lower rows wait on a marker file — `biome.json`, `.swiftlint.yml`, `Cargo.toml` — and stay inert in a repository like this one that has none of them, along with the toolchains they would need. A check for a stack with no code yet says so and passes, which is what `salesforce` does here until the first Lightning component arrives.

## Where CI runs

This repository is public, so GitHub's standard Linux runners cost nothing to use and its own CI runs there. A private repository made from it has to choose again (decided 2026-12-18):

- **GitHub Actions run on GitHub's standard Linux runners** (`runs-on: ubuntu-latest`), free and unmetered because this repository is public. On a private repository they are billed by the minute, and macOS at ten times Linux, so there either delete `.github/workflows/ci.yml` and rely on the pre-push hook, or point `runs-on` at a self-hosted runner.
- **The pre-push hook runs the same checks on your Mac** before anything reaches GitHub.

## Updating tools

`mise outdated` lists newer versions of the pinned tools. Update one in its own commit: change `mise.toml`, run `mise install` and `mise lock`, then `scripts/check.sh`, and fix what the new version flags in the same commit. Dependabot proposes dependency and GitHub Actions updates.
