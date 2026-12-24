<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>


# Terraform Azure User Assigned Managed Identity (azapi)

User-assigned managed identities through azapi, with federated credentials, isolation scope and
assignment restrictions, so an identity can be limited to the resource types and region it is for.

[![CI](https://github.com/libre-devops/terraform-azapi-user-assigned-managed-identity/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azapi-user-assigned-managed-identity/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azapi-user-assigned-managed-identity?sort=semver&label=release)](https://github.com/libre-devops/terraform-azapi-user-assigned-managed-identity/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azapi-user-assigned-managed-identity)](./LICENSE)

---

## Overview

The azapi sister of
[terraform-azurerm-user-assigned-managed-identity](https://github.com/libre-devops/terraform-azurerm-user-assigned-managed-identity),
with the same inputs, outputs and checks, so a caller switches by changing only the module source.
It exists for one gap in `azurerm_user_assigned_identity` (azurerm 5.16.0):

- **Assignment restrictions.** `properties.assignmentRestrictions.providers` limits the resource
  providers and resource types an identity can be assigned to. It is in
  `Microsoft.ManagedIdentity/userAssignedIdentities` from api-version 2025-05-31-preview. azurerm
  calls 2024-11-30 and has no argument for it. This module sends it in the identity's own PUT, so
  an identity never exists without its restriction.

The azurerm module (5.1.0 and later) covers the same gap with an opt-in second write
(`azapi_update_resource`) after azurerm has created the identity: two resources per identity, and
a moment between the two writes. Here it is one resource and one write.

Identities are keyed by name. Each one optionally carries:

- **`isolation_scope`**: `None` or `Regional`. A Regional identity can be assigned only to resources
  in its own region and to global resources.
- **`assignment_restrictions`** (preview): the resource providers (`Microsoft.Compute`) or resource
  types (`Microsoft.Web/sites`) the identity can be assigned to.
- **`federated_credentials`** (keyed by credential name) for workload identity federation: an
  external OIDC issuer (GitHub Actions, Kubernetes service accounts, and so on) exchanges its own
  token for the identity, so no client secret ever exists. The audience defaults to the standard
  `api://AzureADTokenExchange`, and a plan-time check catches the duplicate (issuer, subject) pairs
  Azure would reject at the API.

Outputs cover everything composition needs: `principal_ids` (what RBAC assignments target, pairs with
the `role-assignment` module), `client_ids` (what workloads authenticate as), `tenant_ids`, plus ids,
zipmap, and the identities with the attribute names azurerm uses. The resource group is passed by id
and parsed.

## Usage

```hcl
module "user_assigned_managed_identity" {
  source  = "libre-devops/user-assigned-managed-identity/azapi"
  version = "~> 5.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-prd-001"]
  location          = "uksouth"
  tags              = module.tags.tags

  user_assigned_identities = {
    "id-ldo-app-uks-prd-001" = {
      isolation_scope = "Regional"
      assignment_restrictions = {
        providers = ["Microsoft.Web/sites"]
      }
    }

    "id-ldo-ci-uks-prd-001" = {
      federated_credentials = {
        github-main = {
          issuer  = "https://token.actions.githubusercontent.com"
          subject = "repo:libre-devops/my-repo:ref:refs/heads/main"
        }
      }
    }
  }
}
```

The calling stack configures the azapi provider, and registers `Microsoft.ManagedIdentity` (azurerm
5's `resource_providers_to_register`, as the examples do); azapi registers nothing.

## Isolation scope and assignment restrictions

Both limit where an identity can be **assigned**: the resource that runs as the identity. Neither
limits what the identity can reach; that stays with role assignments.

| Input | Values | Unset | Effect |
|-------|--------|-------|--------|
| `isolation_scope` | `None`, `Regional` | sent as `None` | `Regional`: the identity can be assigned only to resources in its own region, and to global resources. |
| `assignment_restrictions.providers` | resource provider namespaces and full resource types | nothing is sent | The identity can be assigned only to resources of the listed providers and types. |

- **Both are part of the identity's own PUT**, at create and on every update, so an identity never
  exists without its restriction. azapi reads the identity on every plan, so either one changed
  outside Terraform shows as a change.
- **Entry format.** `Microsoft.Storage` allows every type of that provider.
  `Microsoft.Storage/storageAccounts` allows that type only. `Microsoft.Storage/*` is how the portal
  shows a whole provider; the API does not accept it, and a validation here refuses it. Azure
  compares entries without case, so the module refuses the same entry in two casings. Azure stores
  and returns the list as it was sent, order and casing included.
- **A refused assignment** fails on the resource that is given the identity, not on the identity:
  `FailedIdentityOperation`, "Azure resource '<resource id>' does not have access to identity
  '<identity id>' with assignment restrictions". Add the resource's type to the list, then assign.
- **The list must cover what the identity is already assigned to.** Azure refuses a list that leaves
  out a type the identity is assigned to, whether an entry is being taken out or a restriction is
  being added to an identity in use: 400 `BadRequest`, "Failed to save properties: Existing
  assignments: ['microsoft.logic/workflows']". Unassign the identity from those resources first, or
  keep their type in the list.
- **Unset is not empty.** With `assignment_restrictions` unset the module leaves the property out of
  the request, and Azure keeps the restriction the identity has; it still shows in the
  `assignment_restrictions` output. `{ providers = [] }` sends an empty list, which removes every
  restriction.
- **Do not PATCH it by hand.** Azure removes every tag from an identity when a PATCH body carries
  no tags. `az identity update --resource-restriction` keeps them.
- **Preview.** Assignment restrictions are in preview, and exist only from api-version
  2025-05-31-preview, the module's default. A validation refuses `assignment_restrictions` with an
  older `user_assigned_identity_api_version`. Isolation scope is also in 2024-11-30.
- **Role.** Setting either is a write on the identity
  (`Microsoft.ManagedIdentity/userAssignedIdentities/write`), which Managed Identity Contributor
  has.

See what an identity holds, and where it is assigned (a new assignment takes about a minute to
appear in the second command):

```bash
az identity show --name <identity> --resource-group <rg> \
  --query "{isolationScope:isolationScope, providers:assignmentRestrictions.providers}"

az identity list-resources --name <identity> --resource-group <rg>
```

Microsoft's descriptions:
[assignment restriction](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/managed-identities-assignment-restriction),
[isolation scope](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/managed-identities-isolation-scope).

## Same interface as the azurerm module

Every input, output and check of terraform-azurerm-user-assigned-managed-identity (5.1.0) is here
with the same name, type and default: `resource_group_id`, `location`, `tags`,
`user_assigned_identities` (with `tags`, `isolation_scope`, `assignment_restrictions`,
`federated_credentials` and `timeouts`), `user_assigned_identity_api_version`, and the
`creates_at_least_one_identity`, `issuer_subject_pairs_are_unique` and `audience_is_standard` checks.

Added:

| Name | Kind | Default | Purpose |
|------|------|---------|---------|
| `federated_identity_credential_api_version` | input | `2024-11-30` | the federated credentials' PUT, GET and DELETE |
| `schema_validation_enabled` | input | `true` | azapi's embedded schema check at plan; turn it off only for an api-version newer than the provider's schema |

Different:

- **`user_assigned_identities` output.** The azurerm module returns the whole
  `azurerm_user_assigned_identity` objects. This module returns objects with the same attribute
  names (`id`, `name`, `location`, `resource_group_name`, `tags`, `isolation_scope`, `client_id`,
  `principal_id`, `tenant_id`) plus `assignment_restrictions`. `isolation_scope` is `None` here
  where azurerm leaves it null.
- **`assignment_restrictions` output.** Here it is what Azure returns for every identity. In the
  azurerm module it is null for an identity that leaves `assignment_restrictions` unset, because
  that module reads the property only where it writes it.

## ARM calls

The module makes the calls azurerm 5.16.0 makes for `azurerm_user_assigned_identity` and
`azurerm_federated_identity_credential`:

| azurerm | This module |
|---------|-------------|
| PUT the identity at 2024-11-30 with location, tags and `isolationScope` (`None` when unset) | `azapi_resource.this` at `user_assigned_identity_api_version`, the same body plus `assignmentRestrictions` when set |
| PATCH the identity on update (tags, and `isolationScope` when it changed) | PUT of the whole body again |
| PUT each federated credential (issuer, subject, audiences), with a lock on its identity | `azapi_resource.federated_credential` at `federated_identity_credential_api_version`, with `locks` on the identity id |
| GET on read, DELETE on destroy | the same |
| ForceNew on name, resource group and location (identity), name and identity (credential) | azapi replaces on `name`, `parent_id` and `location` |

Timeouts are inputs, per identity and per federated credential. Unset, they are azapi's defaults,
which are also azurerm's for both resources: 30 minutes to create, update and delete, 5 to read.

## Moving from terraform-azurerm-user-assigned-managed-identity

An identity must not be recreated by a move: a new identity has a new principal id and client id,
so every role assignment and every workload that names it breaks. This module carries `moved`
blocks (`moved.tf`) from `azurerm_user_assigned_identity.this` to `azapi_resource.this` and from
`azurerm_federated_identity_credential.this` to `azapi_resource.federated_credential`. Terraform
1.8 and later support a `moved` block across resource types when the target provider implements
state moves; azapi does from 2.1.0, and 2.12.0 fixed the resource identity it hands back, hence
`>= 2.12.0`.

1. Plan the azurerm module call first: it should show no changes, so the state matches Azure.
2. Change only the source (and version) to this module. Keep the module call's name and the
   `user_assigned_identities` keys, so the addresses line up.
3. Make sure `resource_group_id` matches the resource group segment of the identities' ids
   **exactly, casing included**. azapi compares `parent_id` and `name` with case, and a difference
   forces a replacement.
4. Add `provider "azapi" {}` to the calling stack and run `terraform init -upgrade`.
5. Plan. Expect `azapi_resource.this[...] will be updated in-place (moved from
   azurerm_user_assigned_identity.this[...])`, the same for each federated credential, and
   **0 to add, 0 to destroy**. Stop if the plan shows any replacement or destroy of an identity.
   Moving from azurerm module 5.1.0 or later with `assignment_restrictions` set also lists
   `azapi_update_resource.assignment_restrictions[...]` as no longer managed by Terraform, not
   destroyed: that is the azurerm module's second write, which this module replaces with the
   identity's own body (a `removed` block in `moved.tf`).
6. Apply. Each in-place update is one PUT of the body the resource already has, which records the
   body and timeouts in state. The principal ids and client ids do not change.

[`tests/move.tftest.hcl`](./tests/move.tftest.hcl) builds an identity and a federated credential
with the released azurerm module (mocked) and plans this module against the same state: both keep
their ids, and `terraform test -verbose` shows "updated in-place (moved from ...)" and
"0 to add, 2 to change, 0 to destroy". Without `moved.tf` the test fails.

To move back, use a `removed` block (with `lifecycle { destroy = false }`) in this module's place
and an `import` block in the azurerm module's.

## Examples

- [`examples/minimal`](./examples/minimal) - one identity, required inputs only.
- [`examples/complete`](./examples/complete) - the full surface: a CI identity with two GitHub Actions
  federated credentials, an app identity with isolation scope `Regional` and an assignment
  restriction to virtual machines and App Service apps, an identity with an explicit empty
  restriction, and a plain identity.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `federated_credential_audience` | `azapi_resource` | Set audiences (audience in the Libre DevOps module) to `api://AzureADTokenExchange` alone, with USGov or China at the end in those clouds, so that a token issued for something else cannot be exchanged for this identity. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy recipes mirror the action,
including the storage firewall dance; `just e2e` applies an example then always destroys it,
defaulting to `minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in a table
here so the reason is auditable.

There are currently **no exceptions**: the module and its examples scan clean. Federated credentials
exist to remove standing secrets, so there is nothing to waive.

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here recording the reason. Both the file and
the table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.12.0, < 3.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azapi"></a> [azapi](#provider\_azapi) | >= 2.12.0, < 3.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azapi_resource.federated_credential](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.this](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_federated_identity_credential_api_version"></a> [federated\_identity\_credential\_api\_version](#input\_federated\_identity\_credential\_api\_version) | api-version for Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials.<br/>Defaults to 2024-11-30, the version azurerm 5.16.0 uses, where issuer, subject and audiences<br/>are the whole writable body. | `string` | `"2024-11-30"` | no |
| <a name="input_location"></a> [location](#input\_location) | Azure region for the identities. | `string` | n/a | yes |
| <a name="input_resource_group_id"></a> [resource\_group\_id](#input\_resource\_group\_id) | Resource id of the resource group to create the identities in. The name is parsed from it (pass the rg module's ids output). | `string` | n/a | yes |
| <a name="input_schema_validation_enabled"></a> [schema\_validation\_enabled](#input\_schema\_validation\_enabled) | Validate each request against the schema embedded in the azapi provider at plan. On by default:<br/>that schema has both default api-versions. Turn it off only to use an api-version newer than<br/>the provider's schema. | `bool` | `true` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to every identity (merged with any per-identity tags). | `map(string)` | `{}` | no |
| <a name="input_user_assigned_identities"></a> [user\_assigned\_identities](#input\_user\_assigned\_identities) | The user-assigned managed identities to create, keyed by identity name.<br/><br/>isolation\_scope is None or Regional; unset means None. A Regional identity can be assigned only to<br/>resources in its own region and to global resources. None lets it be assigned in any region.<br/><br/>assignment\_restrictions (preview) limits the resources the identity can be assigned to. providers<br/>lists resource provider namespaces (Microsoft.Compute: every type of that provider) or full resource<br/>types (Microsoft.Web/sites: that type only); Azure compares them without case. A wildcard such as<br/>Microsoft.Storage/* is not accepted. Leave assignment\_restrictions unset and the module leaves the<br/>property out of the request, so Azure keeps the restriction the identity has. { providers = [] }<br/>sends an empty list, which removes every restriction. Azure refuses a list that leaves out a type<br/>the identity is assigned to: unassign it from those resources first.<br/><br/>federated\_credentials (keyed by credential name) set up workload identity federation: an external<br/>OIDC issuer (GitHub Actions, Kubernetes, and so on) exchanges its own token for this identity, no<br/>client secret involved. audience defaults to the standard api://AzureADTokenExchange. Azure requires<br/>the (issuer, subject) pair to be unique across an identity's credentials.<br/><br/>timeouts sets an identity's create, read, update and delete timeouts, and each federated credential<br/>has its own timeouts. Each key left unset uses the provider's default (30 minutes to create, update<br/>and delete, 5 to read). | <pre>map(object({<br/>    tags            = optional(map(string))<br/>    isolation_scope = optional(string)<br/><br/>    assignment_restrictions = optional(object({<br/>      providers = optional(list(string), [])<br/>    }))<br/><br/>    federated_credentials = optional(map(object({<br/>      issuer   = string<br/>      subject  = string<br/>      audience = optional(list(string), ["api://AzureADTokenExchange"])<br/><br/>      timeouts = optional(object({<br/>        create = optional(string)<br/>        read   = optional(string)<br/>        update = optional(string)<br/>        delete = optional(string)<br/>      }), {})<br/>    })), {})<br/><br/>    timeouts = optional(object({<br/>      create = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_user_assigned_identity_api_version"></a> [user\_assigned\_identity\_api\_version](#input\_user\_assigned\_identity\_api\_version) | api-version for Microsoft.ManagedIdentity/userAssignedIdentities. Defaults to<br/>2025-05-31-preview, the first version with assignmentRestrictions and the version Azure CLI<br/>2.90.0 uses for identities. isolationScope is also in 2024-11-30, which is enough for<br/>identities that set no assignment\_restrictions. | `string` | `"2025-05-31-preview"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_assignment_restrictions"></a> [assignment\_restrictions](#output\_assignment\_restrictions) | Map of identity name to the resource providers and resource types it can be assigned to, as Azure returns them. An empty list means no restriction; null means the api-version in use does not return the property. |
| <a name="output_client_ids"></a> [client\_ids](#output\_client\_ids) | Map of identity name to the client (application) id (what workloads authenticate as). |
| <a name="output_federated_credential_ids"></a> [federated\_credential\_ids](#output\_federated\_credential\_ids) | Map of "identity\|credential" to federated credential id. |
| <a name="output_federated_credentials"></a> [federated\_credentials](#output\_federated\_credentials) | The federated credentials, keyed "identity\|credential": each one's id, name, identity id, issuer, subject and audience. |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of identity name to resource id. |
| <a name="output_ids_zipmap"></a> [ids\_zipmap](#output\_ids\_zipmap) | Map of identity name to { name, id }, for easy composition with other modules. |
| <a name="output_names"></a> [names](#output\_names) | Map of identity name to name (convenience passthrough). |
| <a name="output_principal_ids"></a> [principal\_ids](#output\_principal\_ids) | Map of identity name to the service principal object id (what RBAC assignments target). |
| <a name="output_resource_group_name"></a> [resource\_group\_name](#output\_resource\_group\_name) | The resource group the identities live in, parsed from resource\_group\_id. |
| <a name="output_tenant_ids"></a> [tenant\_ids](#output\_tenant\_ids) | Map of identity name to the tenant id the identity belongs to. |
| <a name="output_user_assigned_identities"></a> [user\_assigned\_identities](#output\_user\_assigned\_identities) | The identities, keyed by name, with the attribute names azurerm\_user\_assigned\_identity uses (id, name, location, resource\_group\_name, tags, isolation\_scope, client\_id, principal\_id, tenant\_id) plus assignment\_restrictions. |
<!-- END_TF_DOCS -->
