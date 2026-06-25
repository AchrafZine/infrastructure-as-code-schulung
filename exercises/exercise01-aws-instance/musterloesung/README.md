# Basic EC2 Instance with OpenTofu in AWS

## Purpose of Each File

| File | Purpose |
|------|---------|
| `main.tf` | Main infrastructure definition - defines security group, EC2 instance, and Elastic IP |
| `variables.tf` | Configurable parameters (region, instance type, AMI, etc.) |
| `outputs.tf` | Displays useful information after deployment (IP addresses, SSH command) |
| `terraform.tfvars` | (Optional) Custom variable values |

## Prerequisites
- AWS CLI configured (`aws sts get-caller-identity`)
- OpenTofu installed (`tofu version`)

> **Kein manuelles SSH-Schlüsselpaar nötig** — der Private Key wird automatisch von OpenTofu generiert
> und als `<instance_name>-key.pem` im aktuellen Verzeichnis gespeichert.

## Schritt 1: OpenTofu initialisieren

```bash
tofu init
```

Lädt die benötigten Provider herunter (AWS, TLS, local).

## Schritt 2: OpenTofu Files

Create the following files in your project directory:


<details>
<summary><strong><a href="./main.tf"><code>main.tf</code></a></strong></summary>

```bash
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ---------------------------------------------------------------------------
# SSH key pair — generated automatically, no manual creation required
# ---------------------------------------------------------------------------

# Generate an RSA 4096-bit private key in memory
resource "tls_private_key" "web_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# Register the public key in AWS so EC2 can inject it into the instance
resource "aws_key_pair" "web_keypair" {
  key_name   = "${var.instance_name}-key"
  public_key = tls_private_key.web_key.public_key_openssh

  tags = {
    Name      = "${var.instance_name}-key"
    ManagedBy = "OpenTofu"
  }
}

# Save the private key locally so you can SSH into the instance
resource "local_file" "private_key" {
  content         = tls_private_key.web_key.private_key_pem
  filename        = "${path.module}/${var.instance_name}-key.pem"
  file_permission = "0400"
}

# Security Group allowing SSH and HTTP
resource "aws_security_group" "web_sg" {
  name        = "web-server-sg"
  description = "Security group for web server"

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "SSH access"
  }

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTP access"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "web-server-sg"
  }
}

# EC2 Instance with Ubuntu 22.04
resource "aws_instance" "web_server" {
  ami                    = var.ami_id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.web_keypair.key_name
  vpc_security_group_ids = [aws_security_group.web_sg.id]

  user_data = <<-EOF
  #!/bin/bash
  apt update -y
  apt install -y apache2
  systemctl start apache2
  systemctl enable apache2
  echo "<h1>Hello from Ubuntu EC2 Instance - ${var.instance_name}</h1>" > /var/www/html/index.html
  echo "<p>Instance ID: $(curl -s http://169.254.169.254/latest/meta-data/instance-id)</p>" >> /var/www/html/index.html
  echo "<p>Availability Zone: $(curl -s http://169.254.169.254/latest/meta-data/placement/availability-zone)</p>" >> /var/www/html/index.html
EOF

  tags = {
    Name        = var.instance_name
    Environment = "test"
    ManagedBy   = "OpenTofu"
  }
}

# Elastic IP for consistent access
resource "aws_eip" "web_eip" {
  instance = aws_instance.web_server.id
  domain   = "vpc"

  tags = {
    Name = "${var.instance_name}-eip"
  }
}
```
</details>

<details>
<summary><strong><a href="./variables.tf"><code>variables.tf</code></a></strong></summary>

```bash
variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "ami_id" {
  description = "AMI ID for EC2 instance - Ubuntu 22.04 LTS (us-east-1)"
  type        = string
  default     = "ami-0c7217cdde317cfec"
}

variable "instance_type" {
  description = "EC2 instance type (t2.micro is free tier eligible)"
  type        = string
  default     = "t2.micro"
}

variable "instance_name" {
  description = "Name tag for EC2 instance"
  type        = string
  default     = "Basic-Web-Server"
}
```
</details>

<details>
<summary><strong><a href="./outputs.tf"><code>outputs.tf</code></a></strong></summary>

```bash
output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.web_server.id
}

output "public_ip" {
  description = "Public IP address of the EC2 instance"
  value       = aws_eip.web_eip.public_ip
}

output "public_dns" {
  description = "Public DNS name of the EC2 instance"
  value       = aws_eip.web_eip.public_dns
}

output "security_group_id" {
  description = "ID of the security group"
  value       = aws_security_group.web_sg.id
}

output "private_key_path" {
  description = "Path to the auto-generated private key file saved on this machine"
  value       = local_file.private_key.filename
}

output "ssh_command" {
  description = "SSH command to connect to the instance using auto-generated key"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.web_eip.public_ip}"
}

output "website_url" {
  description = "URL to access the web server"
  value       = "http://${aws_eip.web_eip.public_ip}"
}
```
</details>

## Schritt 2: Deploy the EC2 Instance

```bash
# Initialize OpenTofu (downloads AWS + TLS + local providers)
tofu init

# Review what will be created
tofu plan

# Deploy the infrastructure
tofu apply -auto-approve
```

**Expected output during deployment:**
```
aws_security_group.web_sg: Creating...
aws_security_group.web_sg: Creation complete after 4s
aws_instance.web_server: Creating...
aws_instance.web_server: Creation complete after 34s
aws_eip.web_eip: Creating...
aws_eip.web_eip: Creation complete after 4s

Apply complete! Resources: 4 added, 0 changed, 0 destroyed.

Outputs:

instance_id = "i-xxxxxxxxxxxxxxxxx"
public_dns = "ec2-xxx-xxx-xxx-xxx.compute-1.amazonaws.com"
public_ip = "xxx.xxx.xxx.xxx"
security_group_id = "sg-xxxxxxxxxxxxxxxxx"
private_key_path = "/pfad/zu/Basic-Web-Server-key.pem"
ssh_command = "ssh -i ./Basic-Web-Server-key.pem ubuntu@xxx.xxx.xxx.xxx"
website_url = "http://xxx.xxx.xxx.xxx"
```

> Der Private Key (`Basic-Web-Server-key.pem`) wird automatisch im Projektverzeichnis gespeichert.

## Schritt 3: Wait for Instance Initialization

The user_data script needs time to install Apache. Wait 90 seconds:

```bash
echo "Waiting 90 seconds for Apache to install..."
sleep 90
```

## Schritt 4: Test the Deployment

### Test 1: Web Server Access
```bash
curl $(tofu output -raw website_url)
```

**Expected output:**
```html
<h1>Hello from Ubuntu EC2 Instance - Basic-Web-Server</h1>
<p>Instance ID: i-0bb6241f7795d0d64</p>
<p>Availability Zone: us-east-1a</p>
```

### Test 2: SSH Connection
```bash
ssh -i $(tofu output -raw private_key_path) ubuntu@$(tofu output -raw public_ip)
```

**Expected output:**
```
Welcome to Ubuntu 22.04.3 LTS (GNU/Linux 6.2.0-1017-aws x86_64)

 * Documentation:  https://help.ubuntu.com
 * Management:     https://landscape.canonical.com
 * Support:        https://ubuntu.com/advantage

  System information as of Thu May 14 08:31:36 UTC 2026

  System load:  0.0               Processes:             100
  Usage of /:   25.5% of 7.57GB   Users logged in:       0
  Memory usage: 23%               IPv4 address for eth0: 172.31.42.10
  Swap usage:   0%

ubuntu@ip-172-31-42-10:~$
```

### Test 3: Check Apache Status (from within SSH)
```bash
sudo systemctl status apache2
```

**Expected output:**
```
● apache2.service - The Apache HTTP Server
     Loaded: loaded (/lib/systemd/system/apache2.service; enabled; vendor preset: enabled)
     Active: active (running) since Thu 2026-05-14 08:23:19 UTC; 8min ago
       Docs: https://httpd.apache.org/docs/2.4/
   Main PID: 2163 (apache2)
      Tasks: 55 (limit: 1121)
     Memory: 5.4M
        CPU: 61ms
     CGroup: /system.slice/apache2.service
              ├─2163 /usr/sbin/apache2 -k start
              ├─2165 /usr/sbin/apache2 -k start
              └─2166 /usr/sbin/apache2 -k start
```

### Test 4: View Web Page Content (from within SSH)
```bash
cat /var/www/html/index.html
```

**Expected output:**
```html
<h1>Hello from Ubuntu EC2 Instance - Basic-Web-Server</h1>
<p>Instance ID: i-0bb6241f7795d0d64</p>
<p>Availability Zone: us-east-1a</p>
```

### Test 5: Get Instance Outputs
```bash
tofu output
```

**Expected output:**
```
instance_id = "i-0bb6241f7795d0d64"
public_dns = "ec2-32-195-228-156.compute-1.amazonaws.com"
public_ip = "32.195.228.156"
security_group_id = "sg-097b4e17cdf791dff"
private_key_path = "./Basic-Web-Server-key.pem"
ssh_command = "ssh -i ./Basic-Web-Server-key.pem ubuntu@32.195.228.156"
website_url = "http://32.195.228.156"
```

## Schritt 5: Modify the Web Page (Optional)

```bash
# SSH into the instance
ssh -i $(tofu output -raw private_key_path) ubuntu@$(tofu output -raw public_ip)

# Edit the webpage
sudo nano /var/www/html/index.html

# Make your changes, save (Ctrl+X, Y, Enter)

# Exit SSH
exit

# Test the changes
curl $(tofu output -raw website_url)
```

## Schritt 6: Access the Web Page from a Browser (Optional)

After deployment, you can access your web page in two ways:

### Method 1: Using the Public IP Address

1. **Get the public IP address:**
   ```bash
   tofu output -raw public_ip
   ```
   Expected output: `32.195.228.156`

2. **Open your web browser** (Chrome, Firefox, Safari, Edge, etc.)

3. **Enter the IP address** in the address bar:
   ```
   http://32.195.228.156
   ```

4. **Expected result:** You should see the web page displaying:
   ```
   Hello from Ubuntu EC2 Instance - Basic-Web-Server
   Instance ID: i-0bb6241f7795d0d64
   Availability Zone: us-east-1a
   ```

### Method 2: Using the Public DNS Name

1. **Get the public DNS:**
   ```bash
   tofu output -raw public_dns
   ```
   Expected output: `ec2-32-195-228-156.compute-1.amazonaws.com`

2. **Enter the DNS name** in your browser:
   ```
   http://ec2-32-195-228-156.compute-1.amazonaws.com
   ```

**Expected webpage display:**
```
Hello from Ubuntu EC2 Instance - Basic-Web-Server

Instance ID: i-0bb6241f7795d0d64
Availability Zone: us-east-1a
```

### Quick Browser Access One-Liner:

```bash
# Save the URL to a variable and display it
echo "Open this URL in your browser: $(tofu output -raw website_url)"
```

### Troubleshooting Browser Access:

| Issue | Solution |
|-------|----------|
| **Page doesn't load** | Wait 90 seconds for Apache to finish installing |
| **Connection refused** | Check security group allows port 80: `tofu output security_group_id` |
| **Page shows error** | Verify Apache is running: `ssh -i $(tofu output -raw private_key_path) ubuntu@$(tofu output -raw public_ip) "sudo systemctl status apache2"` |
| **Can't reach site** | Ensure you're using `http://` not `https://` (we didn't configure SSL) |


## Schritt 7: Clean Up Resources

When finished, destroy all resources to avoid charges:

```bash
# Destroy infrastructure
tofu destroy -auto-approve

# Remove local key file (optional)
rm -f ./Basic-Web-Server-key.pem
```

**Expected output during destroy:**
```
aws_eip.web_eip: Destroying... [id=eipalloc-xxxxxxxxxxxxxxxxx]
aws_eip.web_eip: Destruction complete
aws_instance.web_server: Destroying... [id=i-xxxxxxxxxxxxxxxxx]
aws_instance.web_server: Destruction complete
aws_security_group.web_sg: Destroying... [id=sg-xxxxxxxxxxxxxxxxx]
aws_security_group.web_sg: Destruction complete

Destroy complete! Resources: 4 destroyed.
```

## Troubleshooting

| Issue | Solution |
|-------|----------|
| **SSH Permission denied** | Use correct username: `ubuntu@` (not `ec2-user@`) |
| **Key permissions error** | The auto-generated key already has correct permissions (`chmod 400`) |
| **Connection timeout** | Check security group allows port 22 and 80 |
| **"dnf: command not found"** | Your AMI is Ubuntu, use `apt` instead of `dnf` |

## Cost Information

- **t2.micro instance:** Free tier eligible (750 hours/month)
- **Elastic IP:** Free when attached to running instance
- **EBS volume (8GB):** Included in free tier
- **Total monthly cost:** $0 (within free tier limits)

## Important Notes

1. **Never commit `.pem` files or `terraform.tfstate` to Git** — add `*.pem` to `.gitignore`
2. **Always destroy resources when not in use** to avoid charges
3. **User data script only runs on first boot** - destroy and recreate to apply changes
4. **Der SSH-Schlüssel wird automatisch generiert** — kein manuelles `aws ec2 create-key-pair` oder `chmod 400` nötig