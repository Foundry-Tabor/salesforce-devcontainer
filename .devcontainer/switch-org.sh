#!/usr/bin/env bash
# Points this clone at a different org by copying .devcontainer/.env.<name>
# over .devcontainer/.env. Works from the Mac or inside the container; either
# way the change only takes effect after "Dev Containers: Rebuild Container",
# because .env is read once at container start (runArgs --env-file).
#
#   .devcontainer/switch-org.sh            list the .env.<name> files you have
#   .devcontainer/switch-org.sh <name>     make .env.<name> the active org
#
# .env.<name> files are gitignored (see .gitignore: .env.* except .env.example),
# so they never leave this machine and nothing tracked names an org.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
active="$here/.env"

# Every .env.<name> except the committed template.
candidates=()
for f in "$here"/.env.*; do
    [[ -e "$f" ]] || continue
    [[ "$(basename "$f")" == ".env.example" ]] && continue
    candidates+=("$f")
done

alias_of() { sed -n 's/^DEV_ORG_ALIAS=//p' "$1" | head -n1; }

if [[ $# -eq 0 ]]; then
    if [[ ${#candidates[@]} -eq 0 ]]; then
        echo "No org files yet. Save one per org as .devcontainer/.env.<name>, e.g.:"
        echo "  cp .devcontainer/.env.example .devcontainer/.env.uat   # then edit it"
        exit 0
    fi
    echo "Org files in .devcontainer/ (* = matches the active .env):"
    for f in "${candidates[@]}"; do
        name="${f##*/.env.}"
        mark=" "
        [[ -f "$active" ]] && cmp -s "$f" "$active" && mark="*"
        printf '  %s %-16s %s\n' "$mark" "$name" "$(alias_of "$f")"
    done
    echo
    echo "Switch with:  .devcontainer/switch-org.sh <name>"
    exit 0
fi

name="$1"
src="$here/.env.$name"
if [[ "$name" == "example" ]]; then
    echo ".env.example is the template, not an org. Copy it to .env.<name> and edit that." >&2
    exit 1
fi
if [[ ! -f "$src" ]]; then
    echo "No such org file: .devcontainer/.env.$name" >&2
    echo "Create it from the template:  cp .devcontainer/.env.example .devcontainer/.env.$name" >&2
    exit 1
fi

if [[ -f "$active" ]] && cmp -s "$src" "$active"; then
    echo "Already on \"$name\" ($(alias_of "$src")). Nothing to do."
    exit 0
fi

cp "$src" "$active"
echo "Now targeting \"$name\": DEV_ORG_ALIAS=$(alias_of "$src")"
echo "Rebuild to apply:  ⇧⌘P → Dev Containers: Rebuild Container"
