<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

The full surface of the module, four identities:

- a CI identity with two GitHub Actions federated credentials (workload identity federation, no
  client secret);
- an app identity with per-identity tags, isolation scope `Regional`, and an assignment restriction
  to `Microsoft.Compute/virtualMachines` and `Microsoft.Web/sites`, so it can be assigned only to
  virtual machines and App Service apps in its own region;
- an identity with `assignment_restrictions = { providers = [] }`, the explicit form of "no
  restriction";
- a plain identity with nothing optional set.

Run it with `just e2e complete`, which applies the stack then always destroys it. Identities and
federated credentials are free.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.12.0, < 3.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_rg"></a> [rg](#module\_rg) | libre-devops/rg/azurerm | ~> 5.0 |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/azurerm | ~> 4.0 |
| <a name="module_user_assigned_managed_identity"></a> [user\_assigned\_managed\_identity](#module\_user\_assigned\_managed\_identity) | ../../ | n/a |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in resource names (for example uks). | `string` | `"uks"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Azure region slugs. | `map(string)` | <pre>{<br/>  "eus": "eastus",<br/>  "euw": "westeurope",<br/>  "uks": "uksouth",<br/>  "ukw": "ukwest"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_assignment_restrictions"></a> [assignment\_restrictions](#output\_assignment\_restrictions) | Map of identity name to the resource providers and types it can be assigned to. |
| <a name="output_client_ids"></a> [client\_ids](#output\_client\_ids) | Map of identity name to client (application) id. |
| <a name="output_federated_credential_ids"></a> [federated\_credential\_ids](#output\_federated\_credential\_ids) | Map of "identity\|credential" to federated credential id. |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of identity name to resource id. |
| <a name="output_ids_zipmap"></a> [ids\_zipmap](#output\_ids\_zipmap) | Map of identity name to { name, id }. |
| <a name="output_principal_ids"></a> [principal\_ids](#output\_principal\_ids) | Map of identity name to service principal object id. |
| <a name="output_tenant_ids"></a> [tenant\_ids](#output\_tenant\_ids) | Map of identity name to tenant id. |
<!-- END_TF_DOCS -->
