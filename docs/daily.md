# Daily start — working on an org from its container

You've just turned on the Mac and want to work on this org in VS Code, inside its container. First time on this machine? Do `devcontainer.md` once, then come back here.

## 1. Start the container engine

Open **OrbStack** (or Docker Desktop, whichever you installed) and wait for it to report running. Containers can't start until it's up. If you leave it running between days, skip this.

## 2. Open the project in its container

- Open VS Code → **File › Open Recent** → the project folder. If VS Code was closed while inside the container last time, it reopens inside it automatically.
- Otherwise it offers **Reopen in Container** — accept it, or `⇧⌘P` → _Dev Containers: Reopen in Container_.
- The window title reads `<Project> [Dev Container: <Project>]` and the terminal prompt is the container's. That's the only thing you need to check to know you're in the right place.

A container that has been built before starts in seconds. It only rebuilds if `.devcontainer/` changed (or you asked it to).

## 3. Read the line the terminal prints

The _Authorize Salesforce org_ task prints the target org every time the folder opens:

```text
Salesforce org authorized: dev-sandbox
```

If it prints anything else — a login prompt, a different alias, or an error — you're pointed at the wrong org or the auth has lapsed. Fix that before touching anything:

```text
sf org display                                   # is the token still good?
.devcontainer/switch-org.sh                      # is .env the org you meant? (then rebuild if not)
sf org login web --alias "$DEV_ORG_ALIAS" --instance-url "$DEV_ORG_INSTANCE_URL" --set-default
```

Sandbox sessions expire; expect to log in again every couple of weeks. The task handles it — it opens the browser when it finds no valid auth for the alias.

## 4. Sync git and pick your branch

```text
git fetch --all --prune
git switch main && git pull
```

Then one of:

```text
git switch -c feature/<what-you-are-doing>     # new work
git switch feature/<existing-branch>           # continuing a PR
```

`main` has only reviewed components on it. That's by design — see `README.md`.

## 5. Pull down only what you'll edit

Retrieve the specific components you're about to change, not the org:

```text
sf project retrieve start --metadata LightningComponentBundle:myComponent
sf project retrieve start --metadata ApexClass:MyClass
```

Check `git status` right after: if the retrieve shows changes you didn't make, the org has drifted from the branch — sort that out before editing.

## 6. Work

Edit, then deploy the thing you edited and run its tests:

```text
sf project deploy start --source-dir force-app/main/default/lwc/myComponent
sf project deploy start --source-dir force-app/main/default/classes \
  --test-level RunSpecifiedTests --tests MyClassTest
```

Before you call something done, open `deploy-workbook.md` and check whether it needs a manual step a deploy can't carry (a page grant, a Builder re-save, a permission set assignment). Add the step to the workbook if it's new.

## 7. Before you stop

```text
git add <the files you changed>
git commit
git push -u origin feature/<branch>
gh pr create --base main            # first time only; gh auth login once per container
```

Add the branch's section to `deploy-workbook.md` in the same PR.

## 8. Shutting down

Close the VS Code window; the container stops on its own. The engine can keep running or quit — either is fine, the container and its org auth persist in its volumes until you delete them.

---

## Switching to a different org

Two options, both in `devcontainer.md › A second org`:

- **Another clone in its own folder**, opened in its own window. Two windows, two containers, no crossover. Safest when two people or two long-lived branches are involved.
- **This clone, switched**: `.devcontainer/switch-org.sh <name>` then _Rebuild Container_. Quick when you're just flipping between dev and UAT.

Either way, step 3's line tells you where you are. Read it.

## If something's off

| Symptom                                    | Likely cause                                | Do                                                                    |
| ------------------------------------------ | ------------------------------------------- | --------------------------------------------------------------------- |
| Prompt isn't the container's               | Window opened locally                       | `⇧⌘P` → _Reopen in Container_                                         |
| "No default org" / auth error              | Sandbox session expired or volume reset     | reload the window (task re-runs), or the `sf org login web` in step 3 |
| Login opens in the browser but never ends  | Callback not reaching the CLI               | `devcontainer.md › The IPv6 trap` — check 1717 and `NODE_OPTIONS`     |
| `sf` not found / wrong version             | Container needs a rebuild                   | _Dev Containers: Rebuild Container_                                   |
| Apex language server not starting          | Java missing                                | rebuild; Java 17 comes from the container feature                     |
| Deploy succeeds but the page looks unchanged | Site cache / Builder placement            | see the workbook's gotchas                                            |

---

## When a PR is approved

1. On GitHub: **Squash and merge**. Keep the PR title as the commit subject.

2. Delete the branch when GitHub offers to (or turn on _Settings › General › Automatically delete head branches_ once, and never think about it again).

3. Back in the container:

   ```text
   git switch main && git pull
   git fetch --prune                     # drops the deleted remote branch
   git branch -d feature/<branch>        # drops your local copy
   ```

4. Confirm the workbook's manual-step checklist for that feature is honest for every org it has been deployed to. If a step is still ❌, it stays ❌.

Protect `main` once (_Settings › Branches › Add rule › Require a pull request before merging_) so that this is the only way anything lands there.
