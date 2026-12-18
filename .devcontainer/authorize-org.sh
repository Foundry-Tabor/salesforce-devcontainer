#!/usr/bin/env bash
# Points this container at its org without anyone typing a login command.
# The authorization lives in the .sf named volume, so this is a no-op on every
# start after the first -- including after a container rebuild.
set -uo pipefail

# `sf org login web` binds its OAuth callback server to the name "localhost".
# Node resolves that to ::1 first, so without this the server listens on IPv6
# loopback only, VS Code's port forward arrives on IPv4 127.0.0.1, the redirect
# is refused, and the login fails with AuthTimeoutError minutes later. The
# container normally sets this via containerEnv (see devcontainer.json); this is
# the belt-and-braces copy so the script still works in a container that hasn't
# been rebuilt since that setting was added.
case "${NODE_OPTIONS:-}" in
*--dns-result-order=ipv4first*) ;;
*) export NODE_OPTIONS="${NODE_OPTIONS:-} --dns-result-order=ipv4first" ;;
esac

# Both come from .devcontainer/.env (gitignored, per clone) via the container's
# --env-file; .env.example documents them.
ALIAS="${DEV_ORG_ALIAS:-}"
INSTANCE_URL="${DEV_ORG_INSTANCE_URL:-}"
if [[ -z "$ALIAS" ]]; then
    echo "DEV_ORG_ALIAS is not set - skipping org authorization."
    echo "Create .devcontainer/.env from .devcontainer/.env.example and rebuild the container."
    exit 0
fi

# --skip-connection-status keeps this lookup off the network, so a normal
# start never waits on Salesforce just to decide there's nothing to do.
if sf org list --json --skip-connection-status 2> /dev/null | node -e '
      let raw = "";
      process.stdin.on("data", (chunk) => (raw += chunk));
      process.stdin.on("end", () => {
        const target = process.argv[1];
        let data;
        try {
          data = JSON.parse(raw);
        } catch {
          process.exit(1);
        }
        const orgs = Object.values(data.result ?? {}).flatMap((v) => (Array.isArray(v) ? v : []));
        const found = orgs.some((o) => o.alias === target || (o.aliases ?? []).includes(target));
        process.exit(found ? 0 : 1);
      });
    ' "$ALIAS"; then
    sf config set target-org "$ALIAS" > /dev/null 2>&1
    echo "Salesforce org authorized: $ALIAS"
    exit 0
fi

echo "No Salesforce authorization found for \"$ALIAS\"."

# The callback only has one place to land. If something else already holds 1717
# the login will time out no matter what, so say so now rather than after the
# five-minute wait.
if ss -ltn 2> /dev/null | grep -q ':1717\b'; then
    echo
    echo "WARNING: port 1717 is already in use inside this container."
    echo "That is the OAuth callback port; the login will time out until it is free."
    echo "Find it with:  ss -ltnp | grep 1717"
    echo
fi

echo "Opening the Salesforce login in your browser - log in there and this finishes on its own."
echo

# --instance-url decides which login page opens: test.salesforce.com for any
# sandbox, login.salesforce.com for production, or an org's My Domain to land on
# it directly. Without it the CLI falls back to sfdcLoginUrl in sfdx-project.json.
LOGIN_ARGS=(--alias "$ALIAS" --set-default)
if [[ -n "$INSTANCE_URL" ]]; then
    LOGIN_ARGS+=(--instance-url "$INSTANCE_URL")
fi
if sf org login web "${LOGIN_ARGS[@]}"; then
    exit 0
fi

# The overwhelmingly common failure is the browser never reaching the callback.
echo
echo "Login did not complete. If it ended in \"AuthTimeoutError\", the browser"
echo "could not reach the CLI's callback server. Check that:"
echo "  1. Port 1717 is forwarded (VS Code Ports panel: it must be listening on 1717,"
echo "     not remapped to 1718 because something on your Mac already holds 1717)."
echo "  2. NODE_OPTIONS contains --dns-result-order=ipv4first (currently: ${NODE_OPTIONS:-<unset>})."
echo "     Without it the CLI listens on IPv6 only and the forwarded callback is refused."
exit 1
