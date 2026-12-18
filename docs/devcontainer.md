# Developing in a container

**Why:** every org has its own quirks, and the Salesforce CLI keeps org authorization in your home directory (`~/.sf`, `~/.sfdx`). Work on two orgs from one machine and it is easy to deploy to the wrong one, or to carry one org's settings into another. A dev container gives each org its own home directory, CLI, Java, and extensions — the workspace folder is the only thing shared with your Mac.

**The rule:** one clone of the repo per org, each opened in its own container. The container's org auth is keyed on the clone's folder name, so nothing bleeds between them.

## One-time setup on the Mac

1. Install **one** container engine — OrbStack, Docker Desktop, or Podman. See [Choosing an engine](#choosing-an-engine); the project's container config is identical for all three.
2. Install **VS Code** and the **Dev Containers** extension (`ms-vscode-remote.remote-containers`).
3. Make sure `git` can reach GitHub from your Mac (HTTPS with the macOS keychain, or SSH). VS Code forwards your Git credentials into the container automatically, so you do not need to set them up again inside.

That's it — you do **not** need Node, Java, or the Salesforce CLI on the Mac. They live in the container.

## Choosing an engine

The Dev Containers extension does not care which engine runs the container. It shells out to the `docker` CLI (`build`, `run`, `exec`, `volume`, …) and whatever engine is behind it answers; Podman is accepted as a drop-in for that CLI. Nothing in `.devcontainer/` changes between engines. Pick one:

| Engine                                                              | Install                                                                      | Then                                                                                                                                  |
| ------------------------------------------------------------------- | ---------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| **OrbStack** — recommended on a Mac: fast bind mounts, light on CPU | [orbstack.dev](https://orbstack.dev); open it once                           | Accept the _install command-line tools_ prompt. That puts `docker` on your PATH and makes `orbstack` the active Docker context. Done. |
| **Docker Desktop**                                                  | [docker.com](https://www.docker.com/products/docker-desktop/); start it      | `docker` is on your PATH after the first launch. Done.                                                                                |
| **Podman**                                                          | `brew install podman`, then `podman machine init` and `podman machine start` | In VS Code **user** settings on the Mac set `"dev.containers.dockerPath": "podman"`. Read the Podman notes below.                     |

Apple silicon and Intel both work with all three; the container image is multi-arch.

**Throughout this document, `docker …` means your engine's CLI.** Podman users type `podman` in its place — the subcommands are the same.

**More than one engine installed?** (OrbStack and Docker Desktop can coexist.) The extension talks to whichever is the active Docker context. `docker context ls` shows it (starred); `docker context use orbstack` or `docker context use default` (Docker Desktop) switches.

**Podman notes.** This container is exercised on OrbStack and Docker Desktop. Podman is supported by the Dev Containers extension but has not been run against this project, so on first open check that `node` inside the container can write to the workspace and to `~/.sf`. If it cannot, rootless Podman's user mapping is the cause; VS Code's guidance
([Dev Containers → Docker options → Podman](https://code.visualstudio.com/remote/advancedcontainers/docker-options#_podman))
is to add `"runArgs": ["--userns=keep-id"]` to `devcontainer.json`. Do that in your clone only and **don't commit it** — Docker engines reject that flag. Under `keep-id`, `sudo` inside the container does not work, so also drop the `sudo chown …` clause from `postCreateCommand` locally; `keep-id` already makes `node` the owner of the volumes.

**Not an option (yet):** Apple's `container` CLI on macOS 26. It runs OCI images, but the Dev Containers extension needs a Docker-compatible CLI and API, which it does not provide. Revisit if that changes.

## Opening this project in its container

1. Clone the repo. The folder name matters, because it names the container's auth volumes:

   ```text
   git clone <repo-url> <Project>
   ```

2. Say which org this clone is for. Copy the template and edit `DEV_ORG_ALIAS` and `DEV_ORG_INSTANCE_URL`:

   ```text
   cp .devcontainer/.env.example .devcontainer/.env
   ```

   Skipping this is fine if the org in `.env.example` is the one you want — `initializeCommand` makes the copy on first open. `.env` is gitignored and is read by the container at start (`runArgs: --env-file`), so editing it later means a _Rebuild Container_.

3. Open the folder in VS Code. It will offer **Reopen in Container**; accept it (or `⇧⌘P` → _Dev Containers: Reopen in Container_). The first build takes a few minutes: it pulls a Node image, adds Java 17 for the Apex language server, installs the pinned Salesforce CLI and its `code-analyzer` plugin, and runs `npm ci`.

4. When the terminal prompt appears you are inside the container. Confirm:

   ```text
   sf --version
   java -version
   ```

## Authorizing the org — automatic

**You shouldn't have to do anything.** Opening the folder runs the _Authorize Salesforce org_ task, which either reports the org you're already connected to or opens the Salesforce login in your browser. Log in there and it finishes by itself. There is no command to remember and nothing to re-run after a rebuild.

The pieces, in case one of them needs fixing:

| Piece                      | Where                             | Does what                                                                                       |
| -------------------------- | --------------------------------- | ----------------------------------------------------------------------------------------------- |
| `forwardPorts: [1717]`     | `devcontainer.json`               | Lets the OAuth callback reach the CLI. Without it the login hangs.                              |
| `DEV_ORG_ALIAS`            | `.devcontainer/.env` (gitignored) | Names the org. The only place the alias is written; per clone, never committed.                 |
| `DEV_ORG_INSTANCE_URL`     | `.devcontainer/.env` (gitignored) | Which login page opens: `test.salesforce.com`, `login.salesforce.com`, or a My Domain.          |
| `initializeCommand`        | `devcontainer.json`               | Creates `.env` from `.env.example` on first open, so a fresh clone targets the example org.     |
| `runArgs: --env-file`      | `devcontainer.json`               | Hands `.env` to the container. Change `.env` → _Rebuild Container_ to pick it up.               |
| `authorize-org.sh`         | `.devcontainer/`                  | Checks for an existing authorization; logs in only if there isn't one.                          |
| `switch-org.sh`            | `.devcontainer/`                  | Copies a saved `.env.<name>` over `.env` — see _Switching this clone to another org_.           |
| _Authorize Salesforce org_ | `.vscode/tasks.json`              | Runs `authorize-org.sh` on folder open.                                                         |
| `sfdcLoginUrl`             | `sfdx-project.json`               | `https://test.salesforce.com` — the generic sandbox login; `DEV_ORG_INSTANCE_URL` overrides it. |

Auth survives rebuilds because it's written to `/home/node/.sf`, which is a named volume. The script's check is local (`--skip-connection-status`), so a normal start doesn't wait on Salesforce just to conclude there's nothing to do — you get one line naming the org and the task ends.

To re-authorize by hand at any point (the alias and URL are whatever `.env` says):

```text
sf org login web --alias "$DEV_ORG_ALIAS" --instance-url "$DEV_ORG_INSTANCE_URL" --set-default
```

### Why port 1717 has to be forwarded

This is the part that bites people, so it's worth understanding:

- `sf org login web` starts a small HTTP server on port 1717 **inside the container** and waits for Salesforce to redirect back to `http://localhost:1717/OauthRedirect` with the authorization code. Note the bind address is _not_ automatically `127.0.0.1` — see the IPv6 section below.
- VS Code sets `BROWSER` to a helper that opens URLs **on your Mac**, so the login page appears there and you log in normally.
- Salesforce then redirects _the Mac's browser_ to `localhost:1717`. Without the forward, nothing is listening on the Mac's 1717, the code never reaches the CLI, and the command hangs until it times out — after a login that looked completely successful.

`"forwardPorts": [1717]` closes that loop. VS Code's forwarding agent runs inside the container, so it can reach a `127.0.0.1`-bound listener; this is why `forwardPorts` is the right mechanism and `appPort` (which publishes via the engine and cannot see a loopback-only bind) is not.

**Keep the port at 1717.** The out-of-the-box Salesforce CLI connected app registers `http://localhost:1717/OauthRedirect` as its callback, so a different port fails `redirect_uri` matching. The CLI reads an override from `oauthLocalPort` in `sfdx-project.json` — don't set it. Also make sure nothing else on the Mac is already using 1717: VS Code will silently forward to a different local port if it's taken, which breaks the redirect in exactly the same way.

### The IPv6 trap (this is what actually broke logins)

Forwarding 1717 is necessary but **not sufficient**, and the failure looks identical, which is what made this hard to find.

`sf org login web` binds its callback server to the _name_ `localhost`, not to an address. Node resolves `localhost` to `::1` before `127.0.0.1`, so the server comes up on **IPv6 loopback only**:

```text
$ ss -ltnp | grep 1717
LISTEN 0 511 [::1]:1717 [::]:*    users:(("node",pid=...))
```

VS Code's port forward delivers the callback over **IPv4 `127.0.0.1`**. Nothing is listening there, the redirect is refused, the CLI keeps waiting, and several minutes later you get:

```text
AuthTimeoutError: The authentication session timed out. Please try again.
```

— after a browser login that appeared to succeed. The fix is one env var, set container-wide in `devcontainer.json`:

```jsonc
"containerEnv": {
  "NODE_OPTIONS": "--dns-result-order=ipv4first"
}
```

That flips resolution order so the server binds `127.0.0.1:1717`, where the forward actually lands. It must be container-wide rather than just inside `authorize-org.sh`, so that logins started by the Salesforce extension get it too. `authorize-org.sh` also sets it defensively for containers that haven't been rebuilt since.

To confirm the whole chain is healthy while a login is pending, from a second terminal **inside** the container:

```bash
ss -ltnp | grep 1717                        # expect 127.0.0.1:1717, not [::1]:1717
curl -sv http://host.docker.internal:1717/  # container -> Mac -> forward -> container
```

The second command proves the Mac is forwarding 1717 back in. A refused connection there means the forward is down or remapped; a reply means the loop is closed. (This works because the container can reach the Mac at `host.docker.internal`, so it exercises the exact path the browser uses.)

**What not to use:**

- **`SF_CONTAINER_MODE=true`** — sounds like the answer, is not. It makes `sf org login web` refuse to run at all and tell you to use device login, which no longer exists.
- **"SFDX: Authorize an Org"** from the Command Palette — the extension drives its own login and does not reliably use the forwarded port. Let the task do it, or run `sf org login web` yourself.
- **`sf org login device`** — gone. Salesforce blocked the OAuth device flow for the default CLI connected app on 8/28/2025, and the command has since been removed from the CLI (`sf org login` now lists only `access-token`, `jwt`, `sfdx-url`, and `web`).
- **`sf org login jwt`** — correct for CI, overkill here. It needs a Connected App with a digital certificate, a private key file kept out of the repo, and pre-authorized users. Worth setting up for a pipeline, not for a laptop.

The task prints the target org every time the folder opens, so you always know which org a terminal is pointed at.

## Day to day

Everything runs inside the container exactly as it would on the Mac:

```text
sf project retrieve start --metadata ApexClass:MyClass
sf project deploy start --source-dir force-app --test-level RunSpecifiedTests --tests MyClassTest
sf apex run test --tests MyClassTest --code-coverage
```

The Salesforce extension pack (Apex language server, deploy on save if you enable it, SOQL, LWC tooling) is installed in the container and uses the container's CLI and org.

Check `deploy-workbook.md` before deploying — it lists the manual steps a deploy cannot carry.

## A second org (the reason this exists)

Two ways. The first keeps orgs completely apart; the second is quicker when you're the only one on the machine and just need to flip between environments.

### Separate clone, separate container

1. Clone the repo **again**, into a folder named for the org:

   ```text
   git clone <repo-url> <Project>-uat
   ```

2. In that clone, create the org file and point it at the other org:

   ```text
   cp .devcontainer/.env.example .devcontainer/.env
   ```

   Edit `.env`: `DEV_ORG_ALIAS` to the alias you want (`uat`), and `DEV_ORG_INSTANCE_URL` to `https://test.salesforce.com` for a sandbox, `https://login.salesforce.com` for production, or the org's My Domain URL to land on its login page directly. `.env` is gitignored: nothing tracked changes, so a rebase can't flip the clone back to the other org.

3. Open the folder → _Reopen in Container_. Because the folder name differs, the engine creates **new** auth volumes (`<Project>-uat-sf`, `<Project>-uat-sfdx`), and the container is named after the folder. This container knows nothing about the first org.

4. The authorize task runs on open and walks you through the login for that org, exactly as it did the first time.

Two VS Code windows, two containers, two orgs, no crossover. The same applies to a scratch org, a partial-copy sandbox, or production. If you skip step 2, `initializeCommand` creates `.env` from the example on open — edit `.env` and _Rebuild Container_ to change that. The two clones share the repo but not the container: a Dockerfile change needs a rebuild in each.

### Switching this clone to another org

Keep one `.env.<name>` per org next to `.env.example` — `.env.dev`, `.env.uat`, `.env.prod`. They are gitignored (`.gitignore`: `.env.*` except `.env.example`), so they stay on your machine.

```text
cp .devcontainer/.env.example .devcontainer/.env.uat     # once; edit alias + URL
.devcontainer/switch-org.sh                              # lists them, marks the active one
.devcontainer/switch-org.sh uat                          # copies .env.uat over .env
```

Then `⇧⌘P` → _Dev Containers: Rebuild Container_. The authorize task logs in to the new alias if the volume doesn't have it yet, or just selects it if it does — every org you've logged in to from this clone stays in the same volume under its alias, so switching back is instant. The terminal line on open tells you which one you're on; read it before you deploy.

## Resetting, rebuilding, removing

All the Mac-side commands below are the same on every engine (`podman` for `docker` if that's what you chose). Every engine also has a GUI that lists containers and volumes, if you prefer clicking.

| Want to…                                         | Do                                                                                                                                                                                                   |
| ------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Forget an org's auth for this container          | `sf org logout --target-org "<alias>"` inside the container                                                                                                                                          |
| Wipe **all** auth for a container                | on the Mac: `docker volume rm <Project>-sf <Project>-sfdx` (use the clone's folder name)                                                                                                             |
| Pick up a change to the Dockerfile / CLI version | `⇧⌘P` → _Dev Containers: Rebuild Container_. Auth survives (it's in the volumes)                                                                                                                     |
| Point this clone at a different org              | `switch-org.sh <name>` (or edit `.devcontainer/.env`), then _Rebuild Container_. The old org's auth stays in the volume under its alias; the task logs in to the new one                             |
| Remove a container entirely                      | Close the VS Code window. Then on the Mac, from the clone: `docker ps -a --filter "label=devcontainer.local_folder=$(pwd)"` to find it, `docker rm -f <container>`, then `docker volume rm` as above |

## What lives where

|                                        | Mac                         | Container                                         |
| -------------------------------------- | --------------------------- | ------------------------------------------------- |
| Repo working tree                      | ✅ (bind-mounted)           | ✅ same files                                     |
| Git credentials                        | ✅                          | forwarded by VS Code                              |
| Node, `npm`, Salesforce CLI, Java      | not needed                  | ✅                                                |
| Org auth (`~/.sf`, `~/.sfdx`)          | **not used**                | ✅ in named volumes, per clone; survives rebuilds |
| Browser for the OAuth login            | ✅ yours, opened by VS Code | callback received on forwarded port 1717          |
| Project `.sf/config.json` (target-org) | in the clone (gitignored)   | same file, via the bind mount                     |
| VS Code extensions for Salesforce      | not needed                  | ✅ installed into the container                   |

## Gotchas

- _Reopen in Container_ fails with "docker not found" or a socket error: the engine isn't running (open OrbStack / Docker Desktop, or `podman machine start`), or VS Code launched from the Dock can't see the CLI on its PATH — set `dev.containers.dockerPath` to the full path (OrbStack: `/usr/local/bin/docker`).
- **`sf org login web` hangs forever after you enter your password:** port 1717 isn't reaching the container. Check `"forwardPorts": [1717]` is still in `devcontainer.json`, that VS Code's **Ports** panel shows 1717 forwarded to local port 1717 (not remapped to something else), and that nothing on the Mac is squatting on 1717 — `lsof -i :1717`. Rebuild or reload the window after changing `forwardPorts`.
- The Command Palette's "SFDX: Authorize an Org" doesn't reliably use the forwarded port; run `sf org login web` in the terminal instead.
- The CLI version is pinned in `.devcontainer/Dockerfile`. Bump it on purpose and note it in the workbook; CLI upgrades have changed deploy behaviour before.
- **"To use this extension, first install the `code-analyzer` Salesforce CLI plugin."** The Code Analyzer extension needs the CLI plugin of the same name. The Dockerfile bakes it into the image, and `postStartCommand` installs it on start if it's missing, so a container built before either of those existed just needs a reload — _Developer: Reload Window_ — to pick it up. If it persists, `sf plugins` should list `code-analyzer`; if it doesn't, run `sf plugins install code-analyzer` in the terminal and reload again.
- If `sf` reports "no default org" after a rebuild, the project's `.sf/config.json` is naming an alias the container doesn't have — reload the window and let the authorize task re-run, or run `sf org login web` yourself.
- **The authorize task didn't run on open.** Check `task.allowAutomaticTasks` is `"on"` (it's set in `devcontainer.json`); VS Code otherwise asks permission before running folder-open tasks. _Tasks: Run Task_ → _Authorize Salesforce org_ runs it by hand, and _Terminal: Show All Automatic Tasks_ shows what fired.
- **The login window opens but nothing completes after 5 minutes.** That's `SF_WEB_OAUTH_SERVER_TIMEOUT` in `devcontainer.json` giving up (the CLI's own default is 2 minutes). Reload the window to start over.
- Long-running Apex tests take just as long in the container; run them with `--wait` or in the background.
- `git` inside the container commits as whatever identity VS Code forwarded. Check `git config user.email` once per new container.
