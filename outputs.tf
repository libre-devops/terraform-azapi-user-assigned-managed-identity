output "assignment_restrictions" {
  description = "Map of identity name to the resource providers and resource types it can be assigned to, as Azure returns them. An empty list means no restriction; null means the api-version in use does not return the property."
  value       = { for k, i in azapi_resource.this : k => try(tolist(i.output.properties.assignmentRestrictions.providers), null) }
}

output "client_ids" {
  description = "Map of identity name to the client (application) id (what workloads authenticate as)."
  value       = { for k, i in azapi_resource.this : k => try(i.output.properties.clientId, null) }
}

output "federated_credential_ids" {
  description = "Map of \"identity|credential\" to federated credential id."
  value       = { for k, c in azapi_resource.federated_credential : k => c.id }
}

output "federated_credentials" {
  description = "The federated credentials, keyed \"identity|credential\": each one's id, name, identity id, issuer, subject and audience."
  value = {
    for k, c in azapi_resource.federated_credential : k => {
      id                        = c.id
      name                      = c.name
      user_assigned_identity_id = c.parent_id
      issuer                    = local.federated_credentials[k].issuer
      subject                   = local.federated_credentials[k].subject
      audience                  = local.federated_credentials[k].audience
    }
  }
}

output "ids" {
  description = "Map of identity name to resource id."
  value       = { for k, i in azapi_resource.this : k => i.id }
}

output "ids_zipmap" {
  description = "Map of identity name to { name, id }, for easy composition with other modules."
  value       = { for k, i in azapi_resource.this : k => { name = i.name, id = i.id } }
}

output "names" {
  description = "Map of identity name to name (convenience passthrough)."
  value       = { for k, i in azapi_resource.this : k => i.name }
}

output "principal_ids" {
  description = "Map of identity name to the service principal object id (what RBAC assignments target)."
  value       = { for k, i in azapi_resource.this : k => try(i.output.properties.principalId, null) }
}

output "resource_group_name" {
  description = "The resource group the identities live in, parsed from resource_group_id."
  value       = local.resource_group_name
}

output "tenant_ids" {
  description = "Map of identity name to the tenant id the identity belongs to."
  value       = { for k, i in azapi_resource.this : k => try(i.output.properties.tenantId, null) }
}

output "user_assigned_identities" {
  description = "The identities, keyed by name, with the attribute names azurerm_user_assigned_identity uses (id, name, location, resource_group_name, tags, isolation_scope, client_id, principal_id, tenant_id) plus assignment_restrictions."
  value = {
    for k, i in azapi_resource.this : k => {
      id                      = i.id
      name                    = i.name
      location                = i.location
      resource_group_name     = local.resource_group_name
      tags                    = i.tags
      isolation_scope         = try(i.output.properties.isolationScope, coalesce(var.user_assigned_identities[k].isolation_scope, "None"))
      assignment_restrictions = try(tolist(i.output.properties.assignmentRestrictions.providers), null)
      client_id               = try(i.output.properties.clientId, null)
      principal_id            = try(i.output.properties.principalId, null)
      tenant_id               = try(i.output.properties.tenantId, null)
    }
  }
}
