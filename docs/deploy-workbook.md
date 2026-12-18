# Deploy Workbook — <project>

What is deployed where, the manual steps each feature needs that a deploy can't carry, and the gotchas learned the hard way. Read the relevant section before deploying; add a section for every feature in the same PR that introduces it.

## Orgs

| Alias         | Type    | Role                                   | Login starts at              |
| ------------- | ------- | -------------------------------------- | ---------------------------- |
| `dev-sandbox` | sandbox | feature branches are built and tested  | `https://test.salesforce.com` |

Which org a clone talks to is `.devcontainer/.env`; the aliases above are the only place an org is named in a tracked file. Pinned tooling: the CLI and `code-analyzer` versions in `.devcontainer/Dockerfile` — log a bump here when you make one, with the date and why.

## Deploying a feature branch

1. Open the org's container (`daily.md`), `git switch` the branch, `git pull`.

2. Check-only first, with the feature's tests:

   ```text
   sf project deploy start --source-dir force-app --dry-run \
     --test-level RunSpecifiedTests --tests <FeatureTest>
   ```

3. Real deploy with the same flags, minus `--dry-run`.

4. Walk the feature's **Manual steps** table below and tick each one for this org.

5. Append a line to the feature's **Deploy log**.

<!-- Copy this block for each feature. Keep the branch name in the heading. -->

## Feature: <name> (`feature/<branch>`)

One or two sentences: what it does and who sees it.

### Components

| Component | Type | New / changed | Notes |
| --------- | ---- | ------------- | ----- |
|           |      |               |       |

### Manual steps

Things a metadata deploy does not carry. One column per org; ✅ done, ❌ not yet.

| Step | `dev-sandbox` |
| ---- | ------------- |
|      | ❌            |

### Test path

How to prove it works in the org after the deploy and the manual steps.

1.

### Deploy log

| Date | Org | Who | Result / notes |
| ---- | --- | --- | -------------- |
|      |     |     |                |

## Gotchas worth knowing before the next feature

- (none yet)
