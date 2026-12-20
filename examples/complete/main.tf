locals {
  location = lookup(var.regions, var.loc, "uksouth")
  rg_name  = "rg-${var.short}-${var.loc}-${terraform.workspace}-002"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
  additional_tags = { Application = "terraform-azapi-user-assigned-managed-identity" }
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 5.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

# Complete call: the full surface.
#   - A CI identity with two GitHub Actions federated credentials (workload identity federation: the
#     runner's OIDC token is exchanged for the identity, no client secret).
#   - An app identity that can be assigned only to App Service apps and virtual machines, and only
#     in its own region.
#   - An identity with an explicit empty restriction, which is how a restriction is removed.
#   - A plain identity with nothing optional set.
module "user_assigned_managed_identity" {
  source = "../../"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  user_assigned_identities = {
    "id-${var.short}-ci-${var.loc}-${terraform.workspace}-002" = {
      tags = { Component = "ci" }
      federated_credentials = {
        github-main = {
          issuer  = "https://token.actions.githubusercontent.com"
          subject = "repo:libre-devops/terraform-azapi-user-assigned-managed-identity:ref:refs/heads/main"
        }
        github-pull-requests = {
          issuer  = "https://token.actions.githubusercontent.com"
          subject = "repo:libre-devops/terraform-azapi-user-assigned-managed-identity:pull_request"
        }
      }
    }

    "id-${var.short}-app-${var.loc}-${terraform.workspace}-002" = {
      tags            = { Component = "app" }
      isolation_scope = "Regional"
      assignment_restrictions = {
        providers = [
          "Microsoft.Compute/virtualMachines",
          "Microsoft.Web/sites",
        ]
      }
    }

    "id-${var.short}-open-${var.loc}-${terraform.workspace}-002" = {
      isolation_scope         = "None"
      assignment_restrictions = { providers = [] }
    }

    "id-${var.short}-plain-${var.loc}-${terraform.workspace}-002" = {}
  }
}
