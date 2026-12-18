# Dev container for Salesforce work on this project.
# Node LTS base with git, sudo, and the usual tooling; Java comes from the
# devcontainer feature (see devcontainer.json) for the Apex language server.
FROM mcr.microsoft.com/devcontainers/typescript-node:1-22-bookworm

# Salesforce CLI, pinned. Bump deliberately -- and note it in docs/deploy-workbook.md.
RUN npm install -g @salesforce/cli@2.149.9

# The CLI keeps org auth and config under the user's home. Those paths are
# named volumes (devcontainer.json), so they survive rebuilds but never leave
# this container -- that is the whole point of one container per org.
USER node
RUN mkdir -p /home/node/.sf /home/node/.sfdx

# The Salesforce Code Analyzer extension (devcontainer.json) is only a front
# end for the `code-analyzer` CLI plugin and refuses to start without it:
# "To use this extension, first install the code-analyzer Salesforce CLI
# plugin". Install it here, pinned like the CLI, so a fresh container works
# without a manual `sf plugins install`. This must come after USER node: the
# CLI installs plugins under ~/.local/share/sf, and the extension runs as
# node, so a root-owned install in /root would be invisible to it.
RUN sf plugins install code-analyzer@5.16.0
