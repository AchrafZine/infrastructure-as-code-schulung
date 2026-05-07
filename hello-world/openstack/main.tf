# HELLO WORLD - OpenStack VM mit OpenTofu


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

# --- 3. Daten aus OpenStack lesen (Data Sources) ---
# Wir suchen das CirrOS-Image anhand seines Namens
data "openstack_images_image_v2" "cirros" {
  name        = "cirros-0.6.3-x86_64-disk" 
  most_recent = true
}

# --- 4. Die VM erstellen ---
resource "openstack_compute_instance_v2" "hello_world" {
  name            = "hello-world-vm"
  image_id        = data.openstack_images_image_v2.cirros.id
  flavor_name     = "m1.tiny" 

  network {
    name = "public"
  }

  metadata = {
    created_by = "opentofu"
    purpose    = "hello-world-iac-schulung"
  }
}

# --- 5. Output: IP-Adresse der VM anzeigen ---
output "vm_name" {
  description = "Name der erstellten VM"
  value       = openstack_compute_instance_v2.hello_world.name
}

output "vm_id" {
  description = "ID der erstellten VM"
  value       = openstack_compute_instance_v2.hello_world.id
}

output "vm_network" {
  description = "Netzwerk-Informationen"
  value       = openstack_compute_instance_v2.hello_world.network
}
