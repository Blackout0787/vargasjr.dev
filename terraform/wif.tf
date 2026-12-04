# Portfolio CI identity: one identical terraform-apply SA per (repo, project), provisioned here so child repos carry zero root references.

locals {
  portfolio = [
    { repo = "vargasjr-dev/vargasjr.dev", project = "vargasjr-dev" },
    { repo = "vargasjr-dev/mycadet-cloud", project = "mycadet" },
    { repo = "vargasjr-dev/designer", project = "vargasjr-dev" },
  ]

  projects = toset([for p in local.portfolio : p.project])

  repos = { for p in local.portfolio : p.repo => p }
}

resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions pool"
}

resource "google_iam_workload_identity_pool_provider" "github_oidc" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-oidc"
  display_name                       = "GitHub OIDC"

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
  }

  # Google's STS API rejects GitHub-issuer providers with no attribute
  # condition (HTTP 400). This one is tautological by design — repo
  # restriction is enforced by the bindings below. Don't remove it.
  attribute_condition = "attribute.repository == assertion.repository"
}

resource "google_service_account" "ci" {
  for_each = local.projects

  project    = each.value
  account_id = "terraform-apply"
  # Keyed by project, and a project can host several portfolio repos —
  # do not name the SA after whichever repo won the map collision.
  display_name = "Terraform CI (${each.key})"
}

# One binding per pair: only that repo's Actions tokens may impersonate it.
# create_before_destroy: the member attribute is ForceNew, so a repo rename
# here replaces the binding — creating the new principalSet grant BEFORE
# destroying the old one keeps both repo names valid during the transition
# (no CI lockout window while the rename lands).
resource "google_service_account_iam_member" "ci_impersonation" {
  for_each = local.repos

  service_account_id = google_service_account.ci[each.value.project].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${each.value.repo}"

  lifecycle {
    create_before_destroy = true
  }
}

# Each CI SA administers its own project's infrastructure.
resource "google_project_iam_member" "ci_project" {
  for_each = local.projects

  project = each.value
  role    = "roles/editor"
  member  = "serviceAccount:${google_service_account.ci[each.key].email}"
}

# Explicit secretmanager.admin on its own project — even though Editor
# normally covers it, CI plans 403'd on secretmanager.versions.access with
# Editor verified live. Explicit grant sidesteps org-policy/basic-role
# edge cases on secret data.
resource "google_project_iam_member" "ci_secret_admin" {
  for_each = local.projects

  project = each.value
  role    = "roles/secretmanager.admin"
  member  = "serviceAccount:${google_service_account.ci[each.key].email}"
}

# The root pair's CI SA maintains this loop from CI: project IAM bindings
# plus SA lifecycle (incl. the workloadIdentityUser grants) in every pair
# project. First apply must be local; afterwards CI is self-sufficient.
resource "google_project_iam_member" "ci_run_admin" {
  for_each = local.projects

  project = each.value
  role    = "roles/run.admin"
  member  = "serviceAccount:${google_service_account.ci[each.key].email}"
}

# Project IAM writes (e.g. service-agent grants in pair repos) are not
# covered by Editor; each CI SA administers its own project's policy.
resource "google_project_iam_member" "ci_project_iam_admin" {
  for_each = local.projects

  project = each.value
  role    = "roles/resourcemanager.projectIamAdmin"
  member  = "serviceAccount:${google_service_account.ci[each.key].email}"
}

resource "google_project_iam_member" "root_ci_project_admin" {
  for_each = local.projects

  project = each.value
  role    = "roles/resourcemanager.projectIamAdmin"
  member  = "serviceAccount:${google_service_account.ci["vargasjr-dev"].email}"
}

resource "google_project_iam_member" "root_ci_sa_admin" {
  for_each = local.projects

  project = each.value
  role    = "roles/iam.serviceAccountAdmin"
  member  = "serviceAccount:${google_service_account.ci["vargasjr-dev"].email}"
}

resource "google_storage_bucket_iam_member" "ci_state" {
  for_each = local.projects

  bucket = "vargasjr-dev-tfstate"
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.ci[each.key].email}"
}

moved {
  from = google_service_account.terraform_apply
  to   = google_service_account.ci["vargasjr-dev"]
}
moved {
  from = google_project_iam_member.terraform_apply_editor
  to   = google_project_iam_member.ci_project["vargasjr-dev"]
}
moved {
  from = google_storage_bucket_iam_member.tfstate_object_admin
  to   = google_storage_bucket_iam_member.ci_state["vargasjr-dev"]
}
moved {
  from = google_service_account_iam_member.ci_impersonation["vargasjr-dev"]
  to   = google_service_account_iam_member.ci_impersonation["vargasjr-dev/vargasjr.dev"]
}
moved {
  from = google_service_account_iam_member.ci_impersonation["mycadet"]
  to   = google_service_account_iam_member.ci_impersonation["vargasjr-dev/mycadet-cloud"]
}


# Read-only log access for the Vargas JR identity (the assistant's creds).
resource "google_project_iam_member" "vargas_jr_logging_viewer" {
  for_each = local.projects

  project = each.value
  role    = "roles/logging.viewer"
  member  = "serviceAccount:${module.shared.vargas_jr_sa}"
}

# Read-only Cloud Run visibility for the assistant's creds (describe services:
# env, traffic) — the debugging door when a deployed service misbehaves.
resource "google_project_iam_member" "vargas_jr_run_viewer" {
  for_each = local.projects

  project = each.value
  role    = "roles/run.viewer"
  member  = "serviceAccount:${module.shared.vargas_jr_sa}"
}
