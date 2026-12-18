# Architecture

How salesforce-devcontainer is put together. Update it in the same change as the code it describes.

## Components

- **The dev container** (`.devcontainer/`): a Node image with Java 17, the pinned Salesforce CLI and `code-analyzer` (`Dockerfile`), and the VS Code extensions. One container per clone, one clone per org; `devcontainer.md` has the details.
- **Org login** (`.devcontainer/authorize-org.sh`): runs on first open, logs in to the org named in `.devcontainer/.env` with `sf org login web`, and keeps the authorization in named volumes keyed on the folder name.
- **Org switching** (`.devcontainer/switch-org.sh`): copies a `.devcontainer/.env.<name>` over `.env`; a rebuild then points the container at that org.
- **The Salesforce DX project** (`force-app/`, `sfdx-project.json`, `config/`): empty in the template. Each project adds only the components it changes, retrieved into a feature branch.
- **The checks** (`scripts/check.sh`, `.husky/`, `.github/workflows/ci.yml`): the same script runs in the hook, by hand, and job by job in CI.

## How data flows

Metadata moves between the org and this repo with `sf project retrieve` and `sf project deploy`, from inside the container. Org credentials stay in the container's named volumes; nothing in git names an org.
