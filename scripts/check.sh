#!/bin/bash
# Every check this project has, in one place. CI runs one check per job, the
# pre-push hook (lefthook.yml) runs the ones that fit what's being pushed
# (in a Salesforce project, Husky's .husky/pre-push runs them all), and you
# run all of them before a commit: what passes here passes there.
#
#   scripts/check.sh               everything that applies to this repo
#   scripts/check.sh shell rust    some of it
#
# Checks for a stack turn on when its config is in the repo: web with
# biome.json, swift with .swiftlint.yml, rust and licenses with Cargo.toml,
# salesforce with sfdx-project.json, tests with an executable scripts/test.sh
# (the project's own test command).
set -euo pipefail
cd "$(dirname "$0")/.."

# Put the pinned tools (mise.toml) on PATH even where mise isn't activated:
# the git hook, a Git app, Claude's shell.
if type -P mise > /dev/null; then
    eval "$(mise env --shell bash)"
fi

everything=(workflows shell toml markdown)
[[ -f biome.json ]] && everything+=(web)
[[ -f .swiftlint.yml ]] && everything+=(swift)
[[ -f Cargo.toml ]] && everything+=(rust licenses)
[[ -f sfdx-project.json ]] && everything+=(salesforce)
[[ -x scripts/test.sh ]] && everything+=(tests)

# Whether the Rust workspace has a crate yet. A new project's workspace lists
# crates/* before there's anything in it, which cargo can't load.
crates_exist=false
if [[ -f Cargo.toml ]]; then
    grep -q '^\[package\]' Cargo.toml && crates_exist=true
    for crate_manifest in crates/*/Cargo.toml; do
        [[ -f "$crate_manifest" ]] && crates_exist=true
    done
fi

# Stop unless the tool $1 is installed; $2 says how to get it.
need() {
    type -P "$1" > /dev/null || {
        echo "$1 is needed for this check: $2" >&2
        exit 1
    }
}

# Run the command that follows "--" on the tracked files matching the git
# pathspecs before it, if there are any. (macOS's bash 3.2 has no namerefs,
# so the file list stays inside this function.)
on_tracked_files() {
    local pathspecs=() matching_files=() file
    while [[ "$1" != "--" ]]; do
        pathspecs+=("$1")
        shift
    done
    shift
    while IFS= read -r -d '' file; do matching_files+=("$file"); done < <(git ls-files -z -- "${pathspecs[@]}")
    [[ ${#matching_files[@]} -gt 0 ]] || return 0
    "$@" "${matching_files[@]}"
}

# The GitHub workflows: jactionlint (a maintained fork of actionlint) for mistakes, zizmor for security.
workflows() {
    [[ -d .github/workflows ]] || {
        echo "no workflows"
        return 0
    }
    need jactionlint "mise install"
    need zizmor "mise install"
    jactionlint
    zizmor --persona=pedantic .github
}

# Shell scripts: shellcheck for bugs, shfmt for layout.
shell() {
    need shellcheck "mise install"
    need shfmt "mise install"
    on_tracked_files '*.sh' -- shellcheck
    on_tracked_files '*.sh' -- shfmt -d
}

# TOML files' layout.
toml() {
    need taplo "mise install"
    RUST_LOG=warn taplo fmt --check
}

# Markdown docs: lint and layout.
markdown() {
    need rumdl "mise install"
    on_tracked_files '*.md' -- rumdl check
}

# HTML, CSS, JavaScript and JSON, with Biome. biome.json picks the files.
web() {
    need biome "mise install"
    biome ci --error-on-warnings
}

# Use the Xcode named in .xcode-version. When a different one is selected
# (or only the Command Line Tools), look for it in /Applications and use it
# for this run; stop if it isn't installed.
need_xcode() {
    local wanted selected candidate
    wanted="Xcode $(cat .xcode-version)"
    selected=$(xcodebuild -version 2> /dev/null | head -n 1) || true
    [[ "$selected" == "$wanted" ]] && return 0
    for candidate in /Applications/Xcode*.app; do
        [[ -d "$candidate" ]] || continue
        if [[ $(DEVELOPER_DIR="$candidate/Contents/Developer" xcodebuild -version 2> /dev/null | head -n 1) == "$wanted" ]]; then
            export DEVELOPER_DIR="$candidate/Contents/Developer"
            return 0
        fi
    done
    echo "this needs $wanted (.xcode-version), which isn't in /Applications: install it or set DEVELOPER_DIR" >&2
    return 1
}

# Swift: swift-format (bundled with Xcode) for layout, SwiftLint for the rest.
swift() {
    [[ -n "$(git ls-files -- '*.swift')" ]] || {
        echo "no Swift files yet"
        return 0
    }
    need_xcode
    need swiftlint "mise install"
    # Generated code is its generator's to format.
    on_tracked_files '*.swift' ':!:*/Generated/*' -- command swift format lint --strict --parallel
    # A project that adopted these rules late lists its existing findings in
    # .swiftlint-baseline.json: they're skipped, anything new fails. Fixing one
    # means regenerating the file (docs/development.md).
    local baseline=()
    [[ -f .swiftlint-baseline.json ]] && baseline=(--baseline .swiftlint-baseline.json)
    swiftlint lint --strict "${baseline[@]+"${baseline[@]}"}"
}

# Rust: format, Clippy with warnings as errors, docs, tests, and no unwrap()
# outside tests.
rust() {
    [[ "$crates_exist" == true ]] || {
        echo "no crates yet"
        return 0
    }
    # Homebrew's cargo ignores rust-toolchain.toml, so check what it picked.
    local channel
    channel=$(sed -n 's/^channel = "\(.*\)"/\1/p' rust-toolchain.toml)
    [[ $(rustc -V) == "rustc $channel "* ]] || {
        echo "rustc is $(rustc -V), not $channel from rust-toolchain.toml: install rustup" >&2
        return 1
    }
    cargo fmt --all --check
    cargo clippy --locked --workspace --all-targets --all-features -- -D warnings -F unsafe_code
    # Tests unwrap freely, so this pass skips them.
    cargo clippy --locked --workspace --lib --bins --all-features -- -D warnings -D clippy::unwrap_used
    RUSTDOCFLAGS="-D warnings" cargo doc --locked --workspace --no-deps
    cargo test --locked --workspace
}

# Rust dependencies: allowed licenses, no advisories, one version of each crate.
licenses() {
    [[ "$crates_exist" == true ]] || {
        echo "no crates yet"
        return 0
    }
    need cargo-deny "mise install"
    cargo-deny check
}

# The Salesforce project, with the tools pinned in package-lock.json: Prettier's
# layout, ESLint on the Lightning components, the SLDS linter (it fails on
# errors; its warnings are listed), and the components' Jest tests.
salesforce() {
    need npm "mise install"
    [[ -d node_modules ]] || npm ci --no-audit --no-fund
    npm run -s prettier:verify
    # ESLint, the SLDS linter and Jest stop with "no files" on an empty project.
    [[ -n "$(git ls-files -- '*/lwc/*' '*/aura/*')" ]] || {
        echo "no Lightning components yet"
        return 0
    }
    npm run -s lint
    npm run -s lint:slds
    npm run -s test:unit
}

# The project's own tests (scripts/test.sh), such as xcodebuild test.
tests() {
    scripts/test.sh
}

requested_checks=("$@")
[[ ${#requested_checks[@]} -gt 0 ]] || requested_checks=("${everything[@]}")
for check in "${requested_checks[@]}"; do
    if [[ " ${everything[*]} " != *" $check "* ]]; then
        echo "unknown check \"$check\": this repo has ${everything[*]}" >&2
        exit 2
    fi
    echo "==> $check"
    "$check"
done
