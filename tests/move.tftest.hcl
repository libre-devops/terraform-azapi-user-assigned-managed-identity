# The route from terraform-azurerm-user-assigned-managed-identity: the first run builds an identity
# with an assignment restriction and a federated credential with the released azurerm module
# (mocked), the second plans this module against the same state. moved.tf must carry the identity
# and the credential across as in-place changes, never a replacement: a replaced identity gets a
# new principal id and loses every role assignment.
#
# The ids are not mocked for azapi here, so the ids asserted below can only have come from the
# azurerm state. Without moved.tf the second run fails: the azurerm resources would be destroyed
# and new ones created.
#
# The azurerm module's azapi_update_resource.assignment_restrictions is in that state too, and
# moved.tf forgets it. Terraform test cannot assert plan actions; `terraform test -verbose` prints
# "azapi_resource.this[...] will be updated in-place (moved from azurerm_user_assigned_identity.this[...])",
# "azapi_update_resource.assignment_restrictions[...] will no longer be managed by Terraform, but
# will not be destroyed" and "Plan: 0 to add, 2 to change, 0 to destroy".

mock_provider "azurerm" {
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"
    }
  }

  mock_resource "azurerm_federated_identity_credential" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001/federatedIdentityCredentials/github-main"
    }
  }
}

mock_provider "azapi" {
  override_during = plan
}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001"
  location          = "uksouth"

  user_assigned_identities = {
    "id-ldo-uks-tst-001" = {
      assignment_restrictions = {
        providers = ["Microsoft.Compute/virtualMachines"]
      }

      federated_credentials = {
        github-main = {
          issuer  = "https://token.actions.githubusercontent.com"
          subject = "repo:libre-devops/example:ref:refs/heads/main"
        }
      }
    }
  }
}

run "azurerm_module_identity" {
  state_key = "identity"

  module {
    source  = "libre-devops/user-assigned-managed-identity/azurerm"
    version = "5.1.0"
  }
}

run "moves_to_azapi_without_replacement" {
  command   = plan
  state_key = "identity"

  assert {
    condition     = azapi_resource.this["id-ldo-uks-tst-001"].id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"
    error_message = "The identity should keep the azurerm module's id: it must move, not be created again."
  }

  assert {
    condition     = join(",", azapi_resource.this["id-ldo-uks-tst-001"].body.properties.assignmentRestrictions.providers) == "Microsoft.Compute/virtualMachines"
    error_message = "The restriction the azurerm module wrote separately should be in the identity's own body here."
  }

  assert {
    condition     = azapi_resource.federated_credential["id-ldo-uks-tst-001|github-main"].id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001/federatedIdentityCredentials/github-main"
    error_message = "The federated credential should keep the azurerm module's id: it must move, not be created again."
  }
}
