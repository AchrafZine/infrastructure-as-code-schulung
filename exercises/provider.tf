# --- 1. Konfiguration des Terraform/OpenTofu Backends ---
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "~> 2.0"
    }
  }
}

# --- 2. Provider-Konfiguration ---
# Die Credentials kommen aus den Umgebungsvariablen (OS_AUTH_URL, OS_USERNAME, etc.)
# NIEMALS Passwörter direkt in den Code schreiben!
provider "openstack" {
  # Keine Credentials hier – sie kommen aus den Umgebungsvariablen
}
