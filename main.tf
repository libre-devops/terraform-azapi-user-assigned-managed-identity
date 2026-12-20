# User-assigned managed identities keyed by name, through azapi. The azapi sister of
# terraform-azurerm-user-assigned-managed-identity, with the same inputs and outputs, for one gap in
# azurerm_user_assigned_identity (azurerm 5.16.0): it has no argument for assignment restrictions
# (properties.assignmentRestrictions, api-version 2025-05-31-preview), which limit the resource
# providers and resource types an identity can be assigned to. azurerm calls api-version 2024-11-30,
# which does not have the property. Here the restriction is part of the identity's own PUT, so an
# identity never exists without it, and a change made outside Terraform shows in the plan.
#
# This file mirrors every ARM call azurerm makes for the two resources:
#   identity:   PUT with location, tags and isolationScope (None when unset, as azurerm sends it),
#               GET on read, DELETE. azurerm updates with a PATCH; azapi PUTs the same body again.
#   credential: PUT with issuer, subject and audiences, GET on read, DELETE, one write at a time
#               per identity.
locals {
  rg                  = provider::azapi::parse_resource_id("Microsoft.Resources/resourceGroups", var.resource_group_id)
  resource_group_name = local.rg.name

  # One instance per (identity, credential), keyed "identity|credential". Keys derive from input map
  # keys only, so they stay known at plan time.
  federated_credentials = {
    for item in flatten([
      for identity_name, identity in var.user_assigned_identities : [
        for cred_name, cred in identity.federated_credentials : {
          key           = "${identity_name}|${cred_name}"
          identity_name = identity_name
          cred_name     = cred_name
          issuer        = cred.issuer
          subject       = cred.subject
          audience      = cred.audience
          timeouts      = cred.timeouts
        }
      ]
    ]) : item.key => item
  }

  # (issuer, subject) pairs per identity, for the uniqueness check (Azure rejects duplicates).
  issuer_subject_pairs = [
    for k, c in local.federated_credentials : "${c.identity_name}|${c.issuer}|${c.subject}"
  ]
}

resource "azapi_resource" "this" {
  for_each = var.user_assigned_identities

  type      = "Microsoft.ManagedIdentity/userAssignedIdentities@${var.user_assigned_identity_api_version}"
  name      = each.key
  parent_id = var.resource_group_id
  location  = var.location
  tags      = merge(var.tags, coalesce(each.value.tags, {}))

  # isolationScope is always sent, None when unset, as azurerm sends it on create.
  # assignmentRestrictions is sent only when the caller sets assignment_restrictions: left out,
  # Azure keeps the restriction the identity has, and the body stays valid at api-versions older
  # than 2025-05-31-preview. { providers = [] } is sent as an empty list, which removes every
  # restriction.
  body = {
    properties = merge(
      { isolationScope = coalesce(each.value.isolation_scope, "None") },
      each.value.assignment_restrictions == null ? {} : {
        assignmentRestrictions = { providers = each.value.assignment_restrictions.providers }
      },
    )
  }

  schema_validation_enabled = var.schema_validation_enabled

  # Read back what the outputs need: azurerm exposes these as computed attributes.
  response_export_values = [
    "properties.assignmentRestrictions.providers",
    "properties.clientId",
    "properties.isolationScope",
    "properties.principalId",
    "properties.tenantId",
  ]

  # Unset keys use azapi's defaults (30m, 5m, 30m, 30m), which are also azurerm's for
  # azurerm_user_assigned_identity.
  timeouts {
    create = each.value.timeouts.create
    read   = each.value.timeouts.read
    update = each.value.timeouts.update
    delete = each.value.timeouts.delete
  }
}

# Workload identity federation: an external OIDC token (matching issuer/subject/audience) is exchanged
# for this identity, so no client secret ever exists.
resource "azapi_resource" "federated_credential" {
  for_each = local.federated_credentials

  type      = "Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials@${var.federated_identity_credential_api_version}"
  name      = each.value.cred_name
  parent_id = azapi_resource.this[each.value.identity_name].id

  body = {
    properties = {
      issuer    = each.value.issuer
      subject   = each.value.subject
      audiences = each.value.audience
    }
  }

  # Azure refuses two credential writes on one identity at the same time. azurerm takes a lock on
  # the parent identity for every credential create, update and delete; this is the same lock.
  locks = [azapi_resource.this[each.value.identity_name].id]

  schema_validation_enabled = var.schema_validation_enabled
  response_export_values    = []

  # Unset keys use azapi's defaults (30m, 5m, 30m, 30m), which are also azurerm's for
  # azurerm_federated_identity_credential.
  timeouts {
    create = each.value.timeouts.create
    read   = each.value.timeouts.read
    update = each.value.timeouts.update
    delete = each.value.timeouts.delete
  }
}
