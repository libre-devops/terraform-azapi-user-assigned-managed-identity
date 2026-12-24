# The secure default of this module's federated credentials. In an HCP Terraform or Terraform Enterprise
# policy set it checks every Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials written
# with azapi_resource, whichever module or resource block it comes from.
policy {
  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = ">= 2.12.0, < 3.0.0"
    }
  }
}

resource_policy "azapi_resource" "federated_credential_audience" {
  enforcement_level = "advisory"

  # Azure compares resource types without case.
  filter = core::startswith(core::lower(attrs.type), "microsoft.managedidentity/userassignedidentities/federatedidentitycredentials@")

  locals {
    audiences = core::toset(core::try(attrs.body.properties.audiences, []))
  }

  enforce {
    # Azure US Government and Azure in China have an audience of their own.
    condition = core::anytrue([
      for cloud in ["", "USGov", "China"] : local.audiences == core::toset(["api://AzureADTokenExchange${cloud}"])
    ])
    error_message = "Set audiences (audience in the Libre DevOps module) to api://AzureADTokenExchange alone, with USGov or China at the end in those clouds, so that a token issued for something else cannot be exchanged for this identity."
  }
}
