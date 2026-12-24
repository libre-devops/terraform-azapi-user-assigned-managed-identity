policytest {
  targets = ["azapi_user_assigned_managed_identity.policy.hcl"]
}

locals {
  credential = "Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials@2024-11-30"
}

# What the module builds when only the required inputs are given.
resource "azapi_resource" "module_defaults" {
  attrs = {
    type = local.credential
    body = {
      properties = {
        issuer    = "https://token.actions.githubusercontent.com"
        subject   = "repo:example/example:ref:refs/heads/main"
        audiences = ["api://AzureADTokenExchange"]
      }
    }
  }
}

resource "azapi_resource" "us_government" {
  attrs = {
    type = local.credential
    body = { properties = { audiences = ["api://AzureADTokenExchangeUSGov"] } }
  }
}

resource "azapi_resource" "china" {
  attrs = {
    type = local.credential
    body = { properties = { audiences = ["api://AzureADTokenExchangeChina"] } }
  }
}

resource "azapi_resource" "another_audience" {
  expect_failure = true
  attrs = {
    type = local.credential
    body = { properties = { audiences = ["api://AzureADTokenExchange", "https://example.com"] } }
  }
}

resource "azapi_resource" "no_audience" {
  expect_failure = true
  attrs = {
    type = local.credential
    body = { properties = {} }
  }
}

# Azure takes the type in any case, and so does the policy.
resource "azapi_resource" "type_in_lower_case" {
  expect_failure = true
  attrs = {
    type = "microsoft.managedidentity/userassignedidentities/federatedidentitycredentials@2024-11-30"
    body = { properties = { audiences = ["https://example.com"] } }
  }
}

# Other azapi resources are left alone.
resource "azapi_resource" "identity" {
  attrs = {
    type = "Microsoft.ManagedIdentity/userAssignedIdentities@2025-05-31-preview"
    body = { properties = { isolationScope = "None" } }
  }
}
