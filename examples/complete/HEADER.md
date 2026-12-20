<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

The full surface of the module, four identities:

- a CI identity with two GitHub Actions federated credentials (workload identity federation, no
  client secret);
- an app identity with per-identity tags, isolation scope `Regional`, and an assignment restriction
  to `Microsoft.Compute/virtualMachines` and `Microsoft.Web/sites`, so it can be assigned only to
  virtual machines and App Service apps in its own region;
- an identity with `assignment_restrictions = { providers = [] }`, the explicit form of "no
  restriction";
- a plain identity with nothing optional set.

Run it with `just e2e complete`, which applies the stack then always destroys it. Identities and
federated credentials are free.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
