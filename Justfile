# kleinbem-secrets sits next to the primary checkout, two levels up from an
# agent workspace (github-config.ws/<name>).
secrets := if path_exists(justfile_directory() / "../kleinbem-secrets") == "true" { justfile_directory() / "../kleinbem-secrets" } else { justfile_directory() / "../../kleinbem-secrets" }
# Read by scripts/r2-env.sh and scripts/gh-app-env.sh.
export KLEINBEM_SECRETS_DIR := secrets

default:
    @just --list

# --- Enforcement (declarative, OpenTofu; state in Cloudflare R2) ----------

# Init the R2 backend. Decrypts sops automatically if env vars are missing.
init:
    #!/usr/bin/env bash
    set -euo pipefail
    TOFU=$(command -v tofu 2>/dev/null || echo "nix develop --command tofu")
    source scripts/r2-env.sh
    $TOFU init -input=false -backend-config=.r2-endpoint.hcl

# Review planned GitHub config changes (imports + in-place updates only).
plan:
    #!/usr/bin/env bash
    set -euo pipefail
    TOFU=$(command -v tofu 2>/dev/null || echo "nix develop --command tofu")
    source scripts/r2-env.sh
    $TOFU init -input=false -backend-config=.r2-endpoint.hcl
    source scripts/gh-app-env.sh
    $TOFU plan

# Apply the GitHub config (settings, rulesets, labels).
apply:
    #!/usr/bin/env bash
    set -euo pipefail
    TOFU=$(command -v tofu 2>/dev/null || echo "nix develop --command tofu")
    source scripts/r2-env.sh
    $TOFU init -input=false -backend-config=.r2-endpoint.hcl
    source scripts/gh-app-env.sh
    $TOFU apply

# Forget a repo's resources from state without touching GitHub (archived repos).
# owner: user (kleinbem) or org (kleinbem-dev), needed when both have the repo.
forget repo owner="":
    #!/usr/bin/env bash
    set -euo pipefail
    case "{{owner}}" in "" | user | org) ;; *) echo "owner must be user or org, got {{owner}}." >&2; exit 1 ;; esac
    TOFU=$(command -v tofu 2>/dev/null || echo "nix develop --command tofu")
    source scripts/r2-env.sh
    $TOFU init -input=false -backend-config=.r2-endpoint.hcl
    # Listed first: a failed listing must not read as "nothing in state".
    listing=$($TOFU state list)
    matches=$(grep -F '["{{repo}}"]' <<<"$listing" || true)
    if [ -n "{{owner}}" ]; then
        matches=$(grep '^module\.{{owner}}\.' <<<"$matches" || true)
    elif grep -q '^module\.user\.' <<<"$matches" && grep -q '^module\.org\.' <<<"$matches"; then
        echo "{{repo}} is in state under both owners: run just forget {{repo}} user (or org)." >&2
        exit 1
    fi
    if [ -z "$matches" ]; then echo "Nothing in state for {{repo}}."; exit 0; fi
    mapfile -t addrs <<<"$matches"
    printf '  %s\n' "${addrs[@]}"
    $TOFU state rm "${addrs[@]}"

# One-time: migrate the existing local state into R2. Not behind `init`: a
# plain init refuses a backend change, and its R2 environment would not reach here.
migrate-state:
    #!/usr/bin/env bash
    set -euo pipefail
    TOFU=$(command -v tofu 2>/dev/null || echo "nix develop --command tofu")
    source scripts/r2-env.sh
    $TOFU init -migrate-state -backend-config=.r2-endpoint.hcl

# --- Observability (read-only reporting) -----------------------------------

# Regenerate DASHBOARD.md + governance-report.json.
report:
    python3 scripts/govern.py report

# Append today's traffic stats to traffic_data/.
traffic:
    python3 scripts/govern.py traffic

# Meta workspace jj operation forwarders:
status-all:
    @if [ -f ../justfile ]; then just -f ../justfile jj::status-all; else jj status; fi

save-all message="":
    @if [ -f ../justfile ]; then just -f ../justfile jj::save-all "{{message}}"; else jj describe -m "{{message}}"; fi

diff-all *args="":
    @if [ -f ../justfile ]; then just -f ../justfile jj::diff-all {{args}}; else jj diff {{args}}; fi

pull-all:
    @if [ -f ../justfile ]; then just -f ../justfile jj::pull-all; else jj git fetch && jj rebase -d main@origin; fi

push-all:
    @if [ -f ../justfile ]; then just -f ../justfile jj::push-all; else jj git push; fi

# Describe, sign, and push across the workspace using the meta jj::ship workflow.
[positional-arguments]
ship message="":
    #!/usr/bin/env bash
    set -euo pipefail
    msg="${1-}"
    if [ -f ../justfile ]; then
        exec just -f ../justfile jj::ship "$msg"
    fi
    ref=$(git symbolic-ref --quiet HEAD || true)
    if [[ "$ref" != refs/heads/* ]]; then
        echo "Refusing to ship from a detached HEAD. Create a branch first (e.g. git switch -c <branch>)." >&2
        exit 1
    fi
    branch="${ref#refs/heads/}"
    if [ "$branch" = "main" ]; then
        echo "Refusing to push directly to main. Create a branch first (e.g. git switch -c <branch>)." >&2
        exit 1
    fi
    if ! git diff --quiet || ! git diff --cached --quiet; then
        if [ -z "$msg" ]; then
            echo "Uncommitted changes present; pass a commit message: just ship \"<message>\"." >&2
            exit 1
        fi
        git commit -a -m "$msg"
    elif [ -n "$msg" ]; then
        echo "No tracked or staged changes to commit; publishing existing commits on $branch." >&2
    fi
    git push -u origin "refs/heads/$branch"
    if command -v gh >/dev/null 2>&1; then
        pr_url=$(gh pr list --base main --head "$branch" --state open --json url --jq '.[0].url // empty')
        if [ -n "$pr_url" ]; then
            echo "Updated open PR: $pr_url"
        else
            gh pr create --base main --head "$branch" --fill
        fi
    else
        echo "Pushed $branch to origin. Open a pull request against main."
    fi
