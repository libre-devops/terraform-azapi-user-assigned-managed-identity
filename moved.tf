# A caller moving from terraform-azurerm-user-assigned-managed-identity changes only the module
# source: these blocks move each identity and each federated credential from its azurerm type to
# azapi_resource, so the identities keep their principal and client ids and nothing is replaced.
# azapi converts the state itself (MoveState, azapi 2.1.0 and later; 2.12.0 fixed the resource
# identity it hands back). See the README's "Moving from
# terraform-azurerm-user-assigned-managed-identity".
moved {
  from = azurerm_user_assigned_identity.this
  to   = azapi_resource.this
}

moved {
  from = azurerm_federated_identity_credential.this
  to   = azapi_resource.federated_credential
}

# terraform-azurerm-user-assigned-managed-identity 5.1.0 sets an identity's assignment restrictions
# with an azapi_update_resource after azurerm has created the identity, because azurerm has no
# argument for them. This module sets them on the identity itself, so that resource has no
# counterpart here. Forget it rather than destroy it: destroying an azapi_update_resource sends
# nothing either, and the restrictions stay on the identity.
removed {
  from = azapi_update_resource.assignment_restrictions

  lifecycle {
    destroy = false
  }
}
