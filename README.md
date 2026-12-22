# salesforce-devcontainer

A dev container for Salesforce work: one container per org, each with its own CLI authorization in a named volume keyed on the clone's folder name. Nothing Salesforce-related is installed on your Mac, and nothing tracked in git names an org.

**It ships no Salesforce metadata.** `force-app/` is empty on purpose. What you get is the container, a check suite that runs the same way in four places, and the docs for working this way — not Apex or Lightning components to start from.

## If the org login opens your browser and then times out

That is the IPv6 trap, and having it already solved is most of why this repository exists.

`sf org login web` starts a callback server on port 1717. Node 17 and later resolve `localhost` to `::1` first, so the server binds `[::1]:1717` while VS Code forwards `127.0.0.1:1717`. The redirect reaches nothing, the CLI waits, and the login ends in `AuthTimeoutError`. Nothing in that symptom points at DNS resolution order.

The fix is one setting, in two places that have to stay in step — `containerEnv.NODE_OPTIONS = "--dns-result-order=ipv4first"` in `.devcontainer/devcontainer.json`, mirrored in `.devcontainer/authorize-org.sh` — plus `forwardPorts: [1717]`, which must stay 1717 because it is the default connected app's callback. `docs/devcontainer.md › The IPv6 trap` has the full account.

## Why you would use this

- **The login works.** See above: an afternoon you do not spend, on a symptom that gives you nowhere to look.
- **Several orgs stop fighting over one CLI.** One clone is one org. Authorizations live in named volumes keyed on the folder name, so two containers never contend over the same `~/.sf`. `switch-org.sh` covers the case where one client has several orgs.
- **The checks cannot drift.** `scripts/check.sh` runs identically from a terminal, the pre-commit hook, the pre-push hook and CI, with tools pinned in `mise.lock` and npm pinned by `package-lock.json`.
- **The docs are a worked example of what to write down.** An architecture sketch, a decisions log, a threat model and a deploy workbook — each short, each updated in the same change as the thing it describes.

### Who should not use it

- You want Salesforce scaffolding. There is none.
- You do not use dev containers. Most of the value is the container; take `scripts/check.sh` and `.husky/` and leave the rest.
- You work alone against one org. One clone per org is machinery you will not need.

There is no five-minute demo, because logging in needs a real Salesforce org. The setup below is the shortest honest path.

## What you need

VS Code with the Dev Containers extension, a container engine (OrbStack or Docker Desktop — `docs/devcontainer.md › Choosing an engine` compares them), and an org to log in to.

## Start a repo for a new org

Once per org, or per client where one repo holds several of that client's orgs, one clone each.

1. **Make the repo from this template** and clone it into a folder named for the org. That folder name becomes the container name and the auth-volume key:

   ```text
   gh repo create <Owner>/<Project> --template Foundry-Tabor/salesforce-devcontainer --private --clone
   cd <Project>
   ```

2. **Turn on the checks:** `mise trust && mise install`, then `npm install` — its `prepare` script installs the Husky hooks.

3. **Rename the project** in `sfdx-project.json` (`name`), `package.json` (`name`), and `config/project-scratch-def.json` (`orgName`), then replace this file's title and delete this checklist.

4. **Say which org this clone talks to:**

   ```text
   cp .devcontainer/.env.example .devcontainer/.env
   ```

   `DEV_ORG_ALIAS` is the name the CLI will know the org by. `DEV_ORG_INSTANCE_URL` is where the login starts: `https://test.salesforce.com` for any sandbox, `https://login.salesforce.com` for production or Developer Edition, or the org's My Domain URL to land on its login page directly. `.env` is gitignored.

5. **Open the folder in VS Code → Reopen in Container.** The first build takes a few minutes. When the container is up, the _Authorize Salesforce org_ task opens the login in your browser; log in and it prints `Salesforce org authorized: <alias>`.

6. **Fill in the `Orgs` table** in `docs/deploy-workbook.md`. Aliases and types only — no URLs, usernames or ids.

`docs/daily.md` from here.

## Clone a repo that already exists

1. **Clone into a folder named for the org**, since that name keys the container and its auth volumes: `git clone <repo-url> <Project>`.

2. **Point the clone at its org** — step 4 above. Skip it if `.env.example` already names the org you want; `initializeCommand` copies it on first open.

3. **Reopen in Container**, and log in when the browser opens. That is the only time you log in: later opens print the same line in about a second, rebuilds included.

4. **Check you are where you think you are:**

   ```text
   sf org display                                               # alias, username, instance URL
   sf data query -q "SELECT Name, IsSandbox FROM Organization"  # the org's own name
   ```

**Another org** — UAT, a Full sandbox, production — is either a second clone in a differently named folder with its own `.env`, which means two windows and two containers with no crossover, or the same clone switched with `.devcontainer/switch-org.sh <name>` and a rebuild. `docs/devcontainer.md › A second org` has both.

## What is in it

| | |
| --- | --- |
| `.devcontainer/` | the container, the login script, org switching |
| `scripts/check.sh` | every check, in one command |
| `.husky/` | lint-staged on commit, the whole check suite on push |
| `.github/workflows/ci.yml` | the same checks, job by job |
| `docs/devcontainer.md` | how the container works, and the troubleshooting actually needed |
| `docs/daily.md` | the day-to-day routine |
| `docs/deploy-workbook.md` | what is deployed where, and the manual steps a deploy cannot carry |
| `docs/logging.md` | logging conventions for Apex, Flow and LWC, with a review checklist |
| `docs/architecture.md`, `docs/decisions.md`, `docs/development.md`, `docs/threat-model.md` | how it is built, why, and what it assumes |
| `CLAUDE.md` | the same conventions, for Claude Code sessions |

## Pinned tooling

| What | Where | Version |
| --- | --- | --- |
| Node | `.devcontainer/Dockerfile` base image | 22 (bookworm) |
| Java (Apex language server) | `devcontainer.json` → `features` | 17 |
| `@salesforce/cli` | `.devcontainer/Dockerfile` | 2.149.9 |
| `code-analyzer` plugin | `.devcontainer/Dockerfile` **and** `postStartCommand` | 5.16.0 — bump both together |
| API version | `sfdx-project.json` → `sourceApiVersion` | 67.0 |

Bump on purpose, note it in the workbook, and _Rebuild Container_.

## Two things that will bite you

- **CI billing.** `.github/workflows/ci.yml` points at `ubuntu-latest`, which GitHub does not meter for a public repository but does bill by the minute for a private one. A repo made from this template is private, so choose before you rely on CI: delete `.github/workflows/ci.yml` and let the pre-push hook run the same `scripts/check.sh` on your machine, or point `runs-on` at your own runner.
- **Self-hosted runners and forks.** Repointing `runs-on` at a self-hosted runner changes the security picture completely: a `pull_request` event runs the workflow as the pull request defines it, not as the base branch defines it, so a fork can delete any job-level guard in the same commit that rewrites `scripts/check.sh`. Read `docs/threat-model.md` before doing it.

## How this repo works

- `main` started as the bare DX skeleton and **only ever gains what arrives through a reviewed PR.** It is never a copy of an org. Over time it holds exactly the components the team has changed and reviewed.
- One feature = one branch from `main` = one PR. Retrieve into the branch only the components you will change, and add the feature's section to `docs/deploy-workbook.md` in the same PR.
- PRs are **squash-merged**, so `main` reads as one commit per feature, and the branch is deleted after merge.
- Never merge a whole-org retrieve. To read an org, retrieve it somewhere you will not commit.
- The org is the source of truth for everything _not_ on `main`; `main` is the source of truth for what has been reviewed. Before editing a component already on `main`, retrieve it and check `git status` — a diff means the org drifted, and that is reconciled before new work goes on top.

## License

MIT, in [`LICENSE`](LICENSE). Copy it, change it, use it in client work.

The one condition is that the copyright notice and the permission notice travel with it. That matters more here than for a library: this repository exists to be copied into others, and a copy is where a notice gets dropped. So `LICENSE` stays in a repo made from this one, where it covers what came from here — the container, the checks, the docs — and not the metadata you retrieve into `force-app/`.
