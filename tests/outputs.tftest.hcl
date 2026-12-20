# Output shapes, against the same names and value shapes as
# terraform-azurerm-user-assigned-managed-identity, so a caller can switch module source without
# changing how it reads them. The responses are mocked with the fields azurerm reads into its
# computed attributes.

mock_provider "azapi" {
  override_during = plan

  mock_resource "azapi_resource" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"
    }
  }
}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001"
  location          = "uksouth"
  tags              = { Environment = "tst" }

  user_assigned_identities = {
    "id-ldo-uks-tst-001" = {
      isolation_scope         = "Regional"
      assignment_restrictions = { providers = ["Microsoft.Web/sites"] }
      federated_credentials = {
        github-main = {
          issuer  = "https://token.actions.githubusercontent.com"
          subject = "repo:libre-devops/example:ref:refs/heads/main"
        }
      }
    }
  }
}

run "outputs_match_the_azurerm_module" {
  command = apply

  override_resource {
    target = azapi_resource.this["id-ldo-uks-tst-001"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"
      output = {
        properties = {
          assignmentRestrictions = { providers = ["Microsoft.Web/sites"] }
          clientId               = "11111111-1111-1111-1111-111111111111"
          isolationScope         = "Regional"
          principalId            = "22222222-2222-2222-2222-222222222222"
          tenantId               = "33333333-3333-3333-3333-333333333333"
        }
      }
    }
  }

  override_resource {
    target = azapi_resource.federated_credential["id-ldo-uks-tst-001|github-main"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001/federatedIdentityCredentials/github-main"
    }
  }

  assert {
    condition     = output.ids["id-ldo-uks-tst-001"] == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"
    error_message = "ids should map the identity name to its resource id."
  }

  assert {
    condition     = output.ids_zipmap["id-ldo-uks-tst-001"].name == "id-ldo-uks-tst-001" && output.ids_zipmap["id-ldo-uks-tst-001"].id == output.ids["id-ldo-uks-tst-001"]
    error_message = "ids_zipmap should carry the name and id."
  }

  assert {
    condition     = output.names["id-ldo-uks-tst-001"] == "id-ldo-uks-tst-001"
    error_message = "names should map the identity name to itself."
  }

  assert {
    condition     = output.client_ids["id-ldo-uks-tst-001"] == "11111111-1111-1111-1111-111111111111"
    error_message = "client_ids should come from properties.clientId."
  }

  assert {
    condition     = output.principal_ids["id-ldo-uks-tst-001"] == "22222222-2222-2222-2222-222222222222"
    error_message = "principal_ids should come from properties.principalId."
  }

  assert {
    condition     = output.tenant_ids["id-ldo-uks-tst-001"] == "33333333-3333-3333-3333-333333333333"
    error_message = "tenant_ids should come from properties.tenantId."
  }

  assert {
    condition     = output.assignment_restrictions["id-ldo-uks-tst-001"] == tolist(["Microsoft.Web/sites"])
    error_message = "assignment_restrictions should come from properties.assignmentRestrictions.providers."
  }

  assert {
    condition = (
      output.user_assigned_identities["id-ldo-uks-tst-001"].principal_id == "22222222-2222-2222-2222-222222222222" &&
      output.user_assigned_identities["id-ldo-uks-tst-001"].client_id == "11111111-1111-1111-1111-111111111111" &&
      output.user_assigned_identities["id-ldo-uks-tst-001"].tenant_id == "33333333-3333-3333-3333-333333333333" &&
      output.user_assigned_identities["id-ldo-uks-tst-001"].resource_group_name == "rg-ldo-uks-tst-001" &&
      output.user_assigned_identities["id-ldo-uks-tst-001"].location == "uksouth" &&
      output.user_assigned_identities["id-ldo-uks-tst-001"].isolation_scope == "Regional" &&
      output.user_assigned_identities["id-ldo-uks-tst-001"].tags["Environment"] == "tst"
    )
    error_message = "user_assigned_identities should carry the attribute names azurerm_user_assigned_identity uses."
  }

  assert {
    condition = (
      output.federated_credentials["id-ldo-uks-tst-001|github-main"].name == "github-main" &&
      output.federated_credentials["id-ldo-uks-tst-001|github-main"].user_assigned_identity_id == output.ids["id-ldo-uks-tst-001"] &&
      output.federated_credentials["id-ldo-uks-tst-001|github-main"].issuer == "https://token.actions.githubusercontent.com" &&
      output.federated_credentials["id-ldo-uks-tst-001|github-main"].subject == "repo:libre-devops/example:ref:refs/heads/main" &&
      output.federated_credentials["id-ldo-uks-tst-001|github-main"].audience[0] == "api://AzureADTokenExchange"
    )
    error_message = "federated_credentials should carry id, name, identity id, issuer, subject and audience."
  }

  assert {
    condition     = output.federated_credential_ids["id-ldo-uks-tst-001|github-main"] == output.federated_credentials["id-ldo-uks-tst-001|github-main"].id
    error_message = "federated_credential_ids should map \"identity|credential\" to the credential id."
  }
}
