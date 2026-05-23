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
- SSH key pair in AWS (create one if not exists)

## Step 1: Create an SSH Key Pair

### Via AWS CLI (Recommended):
```bash
# Create a new key pair
aws ec2 create-key-pair \
    --key-name my-key-pair \
    --key-type rsa \
    --key-format pem \
    --query "KeyMaterial" \
    --output text > my-key-pair.pem

# Set correct permissions (required for SSH)
chmod 400 my-key-pair.pem

# Verify the key was created
aws ec2 describe-key-pairs --key-names my-key-pair --region us-east-1
```

**Expected output:**
```json
{
    "KeyPairs": [
        {
            "KeyPairId": "key-xxxxxxxxxxxxx",
            "KeyType": "rsa",
            "Tags": [],
            "CreateTime": "2026-05-14T00:00:00.000000+00:00",
            "KeyName": "my-key-pair",
            "KeyFingerprint": "xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx"
        }
    ]
}
```

> **Important:** Save the `.pem` file securely. You cannot download it again if lost.

## Step 2: Configure OpenTofu Files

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
  }
}

provider "aws" {
  region = var.aws_region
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

# EC2 Instance with Amazon Linux 2023
resource "aws_instance" "web_server" {
  ami                    = var.ami_id
  instance_type          = var.instance_type
  key_name               = var.key_name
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
  description = "AMI ID for EC2 instance - Amazon Linux 2023 (us-east-1)"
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

variable "key_name" {
  description = "SSH key pair name (must exist in AWS)"
  type        = string
  default     = "my-key-pair"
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

output "ssh_command" {
  description = "SSH command to connect to the instance"
  value       = "ssh -i ${var.key_name}.pem ubuntu@${aws_eip.web_eip.public_ip}"
}

output "website_url" {
  description = "URL to access the web server"
  value       = "http://${aws_eip.web_eip.public_ip}"
}
```
</details>

## Step 3: Deploy the EC2 Instance

```bash
# Initialize OpenTofu (downloads AWS provider)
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

Apply complete! Resources: 3 added, 0 changed, 0 destroyed.

Outputs:

instance_id = "i-xxxxxxxxxxxxxxxxx"
public_dns = "ec2-xxx-xxx-xxx-xxx.compute-1.amazonaws.com"
public_ip = "xxx.xxx.xxx.xxx"
security_group_id = "sg-xxxxxxxxxxxxxxxxx"
ssh_command = "ssh -i my-key-pair.pem ubuntu@xxx.xxx.xxx.xxx"
website_url = "http://xxx.xxx.xxx.xxx"
```

## Step 4: Wait for Instance Initialization

The user_data script needs time to install Apache. Wait 90 seconds:

```bash
echo "Waiting 90 seconds for Apache to install..."
sleep 90
```

## Step 5: Test the Deployment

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
ssh -i my-key-pair.pem ubuntu@$(tofu output -raw public_ip)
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
ssh_command = "ssh -i my-key-pair.pem ubuntu@32.195.228.156"
website_url = "http://32.195.228.156"
```

## Step 6: Modify the Web Page (Optional)

```bash
# SSH into the instance
ssh -i my-key-pair.pem ubuntu@$(tofu output -raw public_ip)

# Edit the webpage
sudo nano /var/www/html/index.html

# Make your changes, save (Ctrl+X, Y, Enter)

# Exit SSH
exit

# Test the changes
curl $(tofu output -raw website_url)
```

## Step 7: Access the Web Page from a Browser (Optional)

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
| **Page shows error** | Verify Apache is running: `ssh -i my-key-pair.pem ubuntu@$(tofu output -raw public_ip) "sudo systemctl status apache2"` |
| **Can't reach site** | Ensure you're using `http://` not `https://` (we didn't configure SSL) |


## Step 8: Clean Up Resources

When finished, destroy all resources to avoid charges:

```bash
# Destroy infrastructure
tofu destroy -auto-approve

# Delete the key pair from AWS (optional)
aws ec2 delete-key-pair --key-name my-key-pair --region us-east-1

# Remove local key file (optional)
rm my-key-pair.pem
```

**Expected output during destroy:**
```
aws_eip.web_eip: Destroying... [id=eipalloc-xxxxxxxxxxxxxxxxx]
aws_eip.web_eip: Destruction complete
aws_instance.web_server: Destroying... [id=i-xxxxxxxxxxxxxxxxx]
aws_instance.web_server: Destruction complete
aws_security_group.web_sg: Destroying... [id=sg-xxxxxxxxxxxxxxxxx]
aws_security_group.web_sg: Destruction complete

Destroy complete! Resources: 3 destroyed.
```

## Troubleshooting

| Issue | Solution |
|-------|----------|
| **SSH Permission denied** | Use correct username: `ubuntu@` (not `ec2-user@`) |
| **Key permissions error** | Run `chmod 400 my-key-pair.pem` |
| **Connection timeout** | Check security group allows port 22 and 80 |
| **"dnf: command not found"** | Your AMI is Ubuntu, use `apt` instead of `dnf` |
| **Key fingerprint mismatch** | Delete and recreate key pair (Step 1) |

## Cost Information

- **t2.micro instance:** Free tier eligible (750 hours/month)
- **Elastic IP:** Free when attached to running instance
- **EBS volume (8GB):** Included in free tier
- **Total monthly cost:** $0 (within free tier limits)

## Important Notes

1. **Never commit `.pem` files or `terraform.tfstate` to Git**
2. **Always destroy resources when not in use** to avoid charges
3. **User data script only runs on first boot** - destroy and recreate to apply changes


