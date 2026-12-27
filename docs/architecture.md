# Architecture

High-level GitOps flow and module layout for `github-config`.

## System Overview

```mermaid
flowchart LR
  Repos["repos.tf (Declarative Repo Catalog)"] --> Root["github.tf (kleinbem + kleinbem-dev instances)"]
  Root --> Mod["modules/repos/ (Settings, Rulesets, Labels, Security)"]
  Root --> State["Cloudflare R2 State (backend.tf)"]
  PR["Pull Request"] --> Plan["terraform-plan.yaml"]
  Merge["Merge to main"] --> Apply["terraform-apply.yaml"]
  Govern["scripts/govern.py"] --> Dash["DASHBOARD.md + governance-report.json"]
```

## Layout & Key Entry Points

| Path | Role | Key Entry Points |
|---|---|---|
| `repos.tf` | Declarative map of every managed `kleinbem` and `kleinbem-dev` repository and its settings. | `repos.tf` |
| `github.tf`, `main.tf`, `variables.tf`, `backend.tf` | OpenTofu root configuration, GitHub App authentication (`app_auth`), imports, and R2 state backend. | `github.tf`, `main.tf`, `backend.tf` |
| `modules/repos/` | Reusable Terraform module managing repository settings, branch-protection rulesets, labels, and security features. | `modules/repos/` |
| `scripts/govern.py`, `tests/` | Read-only governance reporter regenerating `DASHBOARD.md` and `governance-report.json`, verified by `tests/test_govern.py`. | `scripts/govern.py`, `tests/test_govern.py` |
| `Justfile`, `flake.nix` | Local OpenTofu/reporting recipes and reproducible dev environment. | `Justfile`, `flake.nix` |

## Invariants

1. **GitOps apply only:** Changes are reviewed via PR plans and applied automatically on merge to `main`, never deleted out-of-band via `gh repo delete`.
2. **GitHub App auth:** Local and CI runs authenticate through `app_auth {}` (`APP_ID`/`APP_PRIVATE_KEY`), never static PATs.
3. **Adoption via imports:** Existing repositories enter state via `import` blocks; decommissioning drops state with `just forget` before removing from `repos.tf`.
