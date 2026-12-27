# github-config

Single source of truth for every owned `kleinbem` repo's GitHub settings,
branch-protection rulesets, standard labels, and security config (secret
scanning + Dependabot). Public repo: it holds no secrets (state in R2,
credentials in Actions secrets), only repo names and settings.

## Layout

| Path | What lives here |
|---|---|
| `repos.tf` | Declares every managed repo + its settings. |
| `github.tf` | One `modules/repos` instance per owner (kleinbem user, kleinbem-dev org), imports, `moved` blocks. |
| `modules/repos/` | The per-repo resources: settings, security, ruleset, Actions policy, labels. |
| `backend.tf` | Cloudflare R2 Terraform state backend. |
| `variables.tf` | Provider auth + shared variables. |
| `scripts/govern.py` | Read-only observability — regenerates `DASHBOARD.md` + `governance-report.json`. |

## Conventions

- **GitOps, not local apply**: open a PR, read the plan in the `plan` check's job summary (`terraform-plan.yaml`; it holds the last 60 kB, a longer plan is complete in the `tofu plan` step log); merging to `main` triggers `terraform-apply.yaml`. `just apply` locally is the exception, not the norm.
- **Auth is GitHub App `app_auth {}`** (`APP_ID`/`APP_PRIVATE_KEY` secrets) — not a PAT. Local and CI use the same mechanism (see `main.tf`'s provider block).
- Existing repos are **adopted via `import` blocks**, never created out-of-band — see the root CLAUDE.md's IaC placement rule (self-contained IaC gets its own repo; this is the canonical example).
- Never delete an IaC-managed resource via `gh repo delete` or the raw API — remove it from Terraform config and apply, or the state orphans and CI breaks on the next run. A repo itself can't leave that way (`prevent_destroy` fails the plan): to stop managing one without deleting it, `just forget <repo> [user|org]` its state entries (the owner when both have a repo of that name), then merge the PR that drops its map entry (`repos.tf`, "Archiving").
- `just report` regenerates `DASHBOARD.md`; it's observability only, never hand-edited.
- `.terraform.lock.hcl` is committed and CI inits with `-lockfile=readonly`. To bump the provider: `tofu init -backend=false -upgrade`, then `tofu providers lock -platform=linux_amd64 -platform=linux_arm64 -platform=darwin_arm64`, and commit the lock.
- The PR `plan` check fails when the plan deletes or replaces a resource or removes a label. If that is intended, add the `allow-destroy` label to the PR; the check reruns on label changes. The apply after the merge checks its own plan the same way against the merged PR's labels (manual runs: the `allow-destroy` input).

## Protected paths (human review required)

Unattended runs must open `--draft` PRs without auto-merge for changes touching:
- `repos.tf`, `github.tf`, `modules/repos/`, `backend.tf`, `main.tf`, `variables.tf`, `.terraform.lock.hcl` (live org/repo rulesets, permissions, provider lock, and state backend)
- `.github/workflows/`, `.github/scripts/destructive-changes.sh`, and `AGENTS.md`
