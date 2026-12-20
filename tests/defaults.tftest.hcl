# Plan-time tests for the module. The azapi provider is mocked, so no credentials and no cloud
# calls are needed:
#   terraform init -backend=false && terraform test
#
# A mocked provider still runs azapi's own configuration validation (resource ids, and the embedded
# schema, since schema_validation_enabled is true by default), so every body below has passed
# azapi's schema for its api-version. The mocked id is used at plan too, so each federated
# credential sees its identity's id.

mock_provider "azapi" {
  override_during = plan

  mock_resource "azapi_resource" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-mock"
    }
  }
}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001"
  location          = "uksouth"
  tags              = { Environment = "tst" }
}

# Identities with merged tags and a federated credential carrying the standard audience default.
run "identities_and_credentials" {
  command = plan

  variables {
    user_assigned_identities = {
      "id-app" = {
        tags = { Component = "app" }
        federated_credentials = {
          github-main = {
            issuer  = "https://token.actions.githubusercontent.com"
            subject = "repo:libre-devops/example:ref:refs/heads/main"
          }
        }
      }
      "id-plain" = {}
    }
  }

  assert {
    condition     = length(azapi_resource.this) == 2
    error_message = "Both identities should be created."
  }

  assert {
    condition     = azapi_resource.this["id-app"].type == "Microsoft.ManagedIdentity/userAssignedIdentities@2025-05-31-preview"
    error_message = "The identity should use the default api-version, 2025-05-31-preview."
  }

  assert {
    condition     = azapi_resource.this["id-app"].parent_id == var.resource_group_id && azapi_resource.this["id-app"].location == "uksouth"
    error_message = "The identity should be created in the resource group passed by id, in the given region."
  }

  assert {
    condition     = azapi_resource.this["id-app"].tags["Environment"] == "tst" && azapi_resource.this["id-app"].tags["Component"] == "app"
    error_message = "Module tags and per-identity tags should merge."
  }

  assert {
    condition     = azapi_resource.this["id-plain"].body.properties.isolationScope == "None"
    error_message = "isolationScope should be sent as None when unset, as azurerm sends it."
  }

  assert {
    condition     = !can(azapi_resource.this["id-plain"].body.properties.assignmentRestrictions)
    error_message = "assignmentRestrictions should be left out of the body when assignment_restrictions is unset."
  }

  assert {
    condition     = azapi_resource.federated_credential["id-app|github-main"].type == "Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials@2024-11-30"
    error_message = "The federated credential should use the default api-version, 2024-11-30."
  }

  assert {
    condition     = azapi_resource.federated_credential["id-app|github-main"].body.properties.audiences[0] == "api://AzureADTokenExchange"
    error_message = "The federated credential audience should default to api://AzureADTokenExchange."
  }

  assert {
    condition     = azapi_resource.federated_credential["id-app|github-main"].name == "github-main"
    error_message = "The credential name should be the map key."
  }

  assert {
    condition     = azapi_resource.federated_credential["id-app|github-main"].parent_id == azapi_resource.this["id-app"].id
    error_message = "The credential should be a child of its identity."
  }

  assert {
    condition     = azapi_resource.federated_credential["id-app|github-main"].locks == tolist([azapi_resource.this["id-app"].id])
    error_message = "The credential should lock on its identity, so writes to one identity go one at a time."
  }

  assert {
    condition     = output.resource_group_name == "rg-ldo-uks-tst-001"
    error_message = "The resource group name should be parsed from resource_group_id."
  }
}

# isolation_scope passes through, and None can be set explicitly.
run "isolation_scope_passthrough" {
  command = plan

  variables {
    user_assigned_identities = {
      "id-isolated" = { isolation_scope = "Regional" }
      "id-global"   = { isolation_scope = "None" }
    }
  }

  assert {
    condition     = azapi_resource.this["id-isolated"].body.properties.isolationScope == "Regional"
    error_message = "isolation_scope Regional should pass through."
  }

  assert {
    condition     = azapi_resource.this["id-global"].body.properties.isolationScope == "None"
    error_message = "isolation_scope None should pass through."
  }
}

# timeouts pass through per identity and per credential; unset keys stay unset (provider default).
run "timeouts_passthrough" {
  command = plan

  variables {
    user_assigned_identities = {
      "id-slow" = {
        timeouts = { create = "45m" }
        federated_credentials = {
          github-main = {
            issuer   = "https://token.actions.githubusercontent.com"
            subject  = "repo:libre-devops/example:ref:refs/heads/main"
            timeouts = { delete = "10m" }
          }
        }
      }
    }
  }

  assert {
    condition     = azapi_resource.this["id-slow"].timeouts.create == "45m" && azapi_resource.this["id-slow"].timeouts.delete == null
    error_message = "The identity's timeouts should pass through, with unset keys left to the provider."
  }

  assert {
    condition     = azapi_resource.federated_credential["id-slow|github-main"].timeouts.delete == "10m" && azapi_resource.federated_credential["id-slow|github-main"].timeouts.create == null
    error_message = "The credential's timeouts should pass through, with unset keys left to the provider."
  }
}

# An invalid isolation_scope is rejected by variable validation.
run "rejects_invalid_isolation_scope" {
  command = plan

  variables {
    user_assigned_identities = {
      "id-bad" = { isolation_scope = "Zonal" }
    }
  }

  expect_failures = [var.user_assigned_identities]
}

# assignment_restrictions is sent as assignmentRestrictions.providers, and passes azapi's embedded
# schema for 2025-05-31-preview.
run "assignment_restrictions_are_sent" {
  command = plan

  variables {
    user_assigned_identities = {
      "id-restricted" = {
        isolation_scope = "Regional"
        assignment_restrictions = {
          providers = ["Microsoft.Compute", "Microsoft.Web/sites"]
        }
      }
    }
  }

  assert {
    condition     = join(",", azapi_resource.this["id-restricted"].body.properties.assignmentRestrictions.providers) == "Microsoft.Compute,Microsoft.Web/sites"
    error_message = "assignment_restrictions.providers should be sent as assignmentRestrictions.providers."
  }

  assert {
    condition     = azapi_resource.this["id-restricted"].body.properties.isolationScope == "Regional"
    error_message = "isolation_scope and assignment_restrictions should be sent together."
  }
}

# An empty list is sent, not left out: it is how a restriction is removed.
run "empty_assignment_restrictions_are_sent" {
  command = plan

  variables {
    user_assigned_identities = {
      "id-empty-list" = { assignment_restrictions = { providers = [] } }
      "id-empty"      = { assignment_restrictions = {} }
    }
  }

  assert {
    condition     = length(azapi_resource.this["id-empty-list"].body.properties.assignmentRestrictions.providers) == 0
    error_message = "{ providers = [] } should send an empty providers list."
  }

  assert {
    condition     = length(azapi_resource.this["id-empty"].body.properties.assignmentRestrictions.providers) == 0
    error_message = "assignment_restrictions = {} should send an empty providers list."
  }
}

# The wildcard form the portal shows is not a value the API takes.
run "rejects_wildcard_provider" {
  command = plan

  variables {
    user_assigned_identities = {
      "id-bad" = { assignment_restrictions = { providers = ["Microsoft.Storage/*"] } }
    }
  }

  expect_failures = [var.user_assigned_identities]
}

# Azure compares the entries without case, so the same entry in two casings is a duplicate.
run "rejects_duplicate_provider" {
  command = plan

  variables {
    user_assigned_identities = {
      "id-bad" = { assignment_restrictions = { providers = ["Microsoft.Web/sites", "microsoft.web/Sites"] } }
    }
  }

  expect_failures = [var.user_assigned_identities]
}

# assignmentRestrictions does not exist before 2025-05-31-preview.
run "rejects_assignment_restrictions_on_an_older_api_version" {
  command = plan

  variables {
    user_assigned_identity_api_version = "2024-11-30"
    user_assigned_identities = {
      "id-restricted" = { assignment_restrictions = { providers = ["Microsoft.Compute"] } }
    }
  }

  expect_failures = [var.user_assigned_identity_api_version]
}

# Without assignment_restrictions the body is valid at the stable api-version too.
run "stable_api_version_without_assignment_restrictions" {
  command = plan

  variables {
    user_assigned_identity_api_version = "2024-11-30"
    user_assigned_identities = {
      "id-stable" = { isolation_scope = "Regional" }
    }
  }

  assert {
    condition     = azapi_resource.this["id-stable"].type == "Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30"
    error_message = "user_assigned_identity_api_version should set the identity's api-version."
  }

  assert {
    condition     = azapi_resource.this["id-stable"].body.properties.isolationScope == "Regional"
    error_message = "isolationScope should be sent at 2024-11-30 too."
  }
}

# Duplicate (issuer, subject) pairs on one identity trip the uniqueness check.
run "flags_duplicate_issuer_subject" {
  command = plan

  variables {
    user_assigned_identities = {
      "id-app" = {
        federated_credentials = {
          one = {
            issuer  = "https://token.actions.githubusercontent.com"
            subject = "repo:libre-devops/example:ref:refs/heads/main"
          }
          two = {
            issuer  = "https://token.actions.githubusercontent.com"
            subject = "repo:libre-devops/example:ref:refs/heads/main"
          }
        }
      }
    }
  }

  expect_failures = [check.issuer_subject_pairs_are_unique]
}

# A non-standard audience trips the advisory check.
run "flags_non_standard_audience" {
  command = plan

  variables {
    user_assigned_identities = {
      "id-app" = {
        federated_credentials = {
          odd = {
            issuer   = "https://token.actions.githubusercontent.com"
            subject  = "repo:libre-devops/example:ref:refs/heads/main"
            audience = ["api://custom"]
          }
        }
      }
    }
  }

  expect_failures = [check.audience_is_standard]
}

# No identities at all trips the advisory check.
run "flags_no_identities" {
  command = plan

  expect_failures = [check.creates_at_least_one_identity]
}
