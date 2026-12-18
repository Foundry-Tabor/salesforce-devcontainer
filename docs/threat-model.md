# Threat model

Revisit this whenever the project starts reading a new kind of input, storing a new kind of data, or talking to a new service.

## What's at stake

Access to client Salesforce orgs: the CLI's authorization for each one, and the data and metadata in them.

## Who might attack, and what stops it

- **A leaked org authorization or URL.** Authorizations live in each container's named volumes, never in the repo. `.env` and `.env.<name>` are gitignored, and only aliases go in tracked files (CLAUDE.md, Org identity).
- **Deploying to the wrong org.** One clone and one container per org, and the container reports its target org every time it opens.
- **A compromised dependency.** npm packages are pinned by `package-lock.json` and updated through Dependabot with a 7-day cooldown; check tools are pinned in `mise.lock`; the CLI is pinned in the Dockerfile.
- **A malicious workflow change, or a pull request from a stranger.** CI runs on GitHub's standard Linux runners, which are thrown away after the job, so a pull request from a fork runs its own code on GitHub's machine and reaches nothing of ours. That is why the workflow carries no fork condition, and the reason is worth stating: a `pull_request` event runs the workflow as the pull request defines it rather than as the base branch defines it — the asymmetry `pull_request_target` exists to provide — so a job-level guard is a tripwire a fork can delete in the same commit, not a wall. A pull request on the sibling `JSONOutput` repository was observed running with its own head's `runs-on` labels, which settles it. What makes a fork's pull request safe here is the runner, not a condition: GitHub hands it a read-only token and no secrets, and this workflow asks for nothing more — `permissions: {}` at the top, `contents: read` on each job, `persist-credentials: false` on checkout. GitHub's _Require approval for all external contributors_ (set 2026-12-15) still gates the first run from a new contributor. Actions are pinned to commits and zizmor checks them. **Point `runs-on` at a self-hosted runner and this analysis no longer holds** — a fork's code would then run on your own machine, where a deletable tripwire is all that stands in front of it — so a repository made from this template that does so needs its own answer here.

## Known gaps

- Code Analyzer runs in the container but isn't in `scripts/check.sh` yet.
