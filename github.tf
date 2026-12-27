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
# them after apply. For repository renames, move `github_repository.this`,
# `github_repository_ruleset.main`, and `github_actions_repository_permissions.this`,
# and forget/re-import the ForceNew name-dependent child resources
# (`github_issue_labels.this`, `github_repository_vulnerability_alerts.this`,
# `github_repository_dependabot_security_updates.this`) under the new name.
