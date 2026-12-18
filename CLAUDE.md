# Working in this repo

Salesforce DX project developed inside a dev container, one container per org. `docs/devcontainer.md` explains the container, `docs/daily.md` the routine, and `docs/deploy-workbook.md` what has been deployed where and the manual steps a deploy can't carry.

## Before you call a change done

- `scripts/check.sh` passes: the workflows, shell, TOML and Markdown checks, and `salesforce` (Prettier in Salesforce's style, ESLint, the SLDS linter and LWC Jest once there are components). Husky runs lint-staged before each commit and the whole script before each push.
- New behavior has a test (an Apex test class, or a Jest test for an LWC), and a fixed bug has a test that failed before the fix.
- The docs that describe what you changed are updated in the same change: `docs/deploy-workbook.md` for a feature, `docs/decisions.md` for a choice someone could later question, `docs/threat-model.md` when it touches org access, secrets or data leaving the org.
- Nothing is turned off to get a check passing. Silence one spot with a reason, or turn a rule off in its config with a comment and a line in `docs/decisions.md`.
- Code style: names spelled out, a doc comment on every function or method saying what it's for, named constants for repeated or unclear values, comments that say why.
- Check tools are pinned in `mise.toml` (and `mise.lock`), and npm packages by `package-lock.json`. Never merge to main, push, or open a pull request without asking Will.

## Org identity

- **One clone = one org.** Which org is `.devcontainer/.env` (gitignored): `DEV_ORG_ALIAS` and `DEV_ORG_INSTANCE_URL`. `.devcontainer/.env.<name>` files hold other orgs; `switch-org.sh <name>` copies one over `.env`, then rebuild.
- Never commit `.env` or `.env.<name>`; only `.env.example` is tracked. Never put an org alias, My Domain URL, username, or token in a tracked file — `sfdx-project.json` keeps the generic `sfdcLoginUrl` and `docs/deploy-workbook.md › Orgs` lists aliases only.
- CLI auth lives in the named volumes `<folder>-sf` / `<folder>-sfdx`, not in the repo.

## Do not touch without reading `docs/devcontainer.md › The IPv6 trap`

- `containerEnv.NODE_OPTIONS = "--dns-result-order=ipv4first"` in `devcontainer.json`, and its mirror in `authorize-org.sh`. Without it `sf org login web` binds `[::1]:1717`, VS Code forwards to `127.0.0.1`, and every login ends in `AuthTimeoutError`.
- `forwardPorts: [1717]` — must stay 1717; it's the default connected app's callback.
- `SF_WEB_OAUTH_SERVER_TIMEOUT` — the 5-minute login window.

## Pinned versions

`@salesforce/cli` and `code-analyzer` are pinned in `.devcontainer/Dockerfile`; the `code-analyzer` version is repeated in `devcontainer.json` `postStartCommand`. Bump all of them together, on purpose, and note it in the workbook.

## Branches and PRs

- `main` holds only components that arrived through a reviewed PR — never a whole-org retrieve. Retrieve into a branch only what you will change.
- One feature = one branch = one PR, squash-merged. The PR adds the branch's section to `docs/deploy-workbook.md`.
- Before editing a component already on `main`, retrieve it and check `git status`; a diff means the org drifted and gets reconciled first.

## Logging

- Apex, Flow and LWC logging follows `docs/logging.md` (Nebula Logger): its four levels, one entry per failure at the boundary that handles it, the parent transaction ID passed through every async hop, and Ids rather than records.
- Check new or changed logging against the review checklist at the end of `docs/logging.md`.
