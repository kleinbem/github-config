# ---------------------------------------------------------------------------
# Repo maps + labels live in repos.tf; the per-repo resources in
# modules/repos, instantiated once per owner below.
# ---------------------------------------------------------------------------

# Adopt existing repos (import, never create); prevent_destroy guards them.
import {
  for_each = local.repos
  to       = module.user.github_repository.this[each.key]
  id       = each.key
}

import {
  for_each = local.org_repos
  to       = module.org.github_repository.this[each.key]
  id       = each.key
}

# The kleinbem user account: the fleet and everything personal.
module "user" {
  source          = "./modules/repos"
  repos           = local.repos
  standard_labels = local.standard_labels
}

# The kleinbem-dev organization: projects meant for others (see repos.tf).
module "org" {
  source          = "./modules/repos"
  repos           = local.org_repos
  standard_labels = local.standard_labels
  providers = {
    github = github.org
  }
}

# Keep `moved` blocks here only while an owner transfer is in flight and remove
# them after apply. For repository renames, only move `github_repository`:
# name-dependent child resources (labels, vulnerability alerts, Dependabot
# updates) treat `repository` as ForceNew, so drop them from state and
# re-import under the new name instead of moving them.
