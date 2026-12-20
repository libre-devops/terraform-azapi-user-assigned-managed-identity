provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs.
  resource_providers_to_register = [
    "Microsoft.ManagedIdentity",
  ]

  storage_use_azuread = true
  use_oidc            = true
}

# azapi creates the identities and their federated credentials. Microsoft.ManagedIdentity is
# registered by the azurerm provider block above, which also creates the resource group.
provider "azapi" {
  use_oidc = true
}
