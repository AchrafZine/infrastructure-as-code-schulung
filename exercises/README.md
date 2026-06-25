# Setup Guide — Infrastructure-as-Code Schulung

AWS Academy learner lab accounts were provided by Hochschule Worms with restricted IAM permissions. OpenStack runs locally via DevStack on a Debian 13 VM, accessible through a VPN connection to the FB Informatik servers.

---

## OpenTofu

→ Official docs for other OS: https://opentofu.org/docs/intro/install/

```bash
# Download installer
curl --proto '=https' --tlsv1.2 -fsSL https://get.opentofu.org/install-opentofu.sh -o install-opentofu.sh

# Make it executable and run
chmod +x install-opentofu.sh
./install-opentofu.sh --install-method deb

# Clean up and verify
rm -f install-opentofu.sh
tofu --version
```

---

## AWS CLI

→ Official docs for other OS: https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html

```bash
snap install aws-cli --classic
aws --version
```

### AWS Credentials

AWS Academy lab credentials expire after **4 hours**. Re-copy them from the AWS Academy console after starting your lab:

```bash
mkdir -p ~/.aws
cat > ~/.aws/credentials << 'EOF'
[default]
aws_access_key_id=<paste-from-aws-academy>
aws_secret_access_key=<paste-from-aws-academy>
aws_session_token=<paste-from-aws-academy>
EOF

cat > ~/.aws/config << 'EOF'
[default]
region=us-east-1
output=json
EOF
```

Test that credentials are valid:

```bash
aws sts get-caller-identity
aws s3 ls
```

---

## OpenStack (DevStack)

→ Official docs: https://docs.openstack.org/devstack/latest/

<details>
<summary><strong> ONLY IF NEEDED – Uninstall previous DevStack first (click to expand)</strong></summary>

```bash
# 1. Run DevStack uninstallers
sudo -u stack -i
cd /opt/stack/devstack
./unstack.sh
./clean.sh
exit

# 2. Stop/disable all DevStack services
sudo systemctl stop 'devstack@*' 2>/dev/null || true
sudo systemctl disable 'devstack@*' 2>/dev/null || true
sudo systemctl reset-failed

# 3. Remove systemd units
sudo rm -f /etc/systemd/system/devstack@*.service
sudo rm -f /etc/systemd/system/devstack-*.service
sudo rm -f /etc/systemd/system/system-devstack.slice
sudo systemctl daemon-reload

# 4. Kill remaining processes
sudo pkill -f devstack 2>/dev/null || true
sudo pkill -f nova 2>/dev/null || true
sudo pkill -f neutron 2>/dev/null || true

# 5. Delete directories
sudo rm -rf /opt/stack
sudo rm -rf /etc/nova /etc/neutron /etc/keystone /etc/cinder \
            /etc/glance /etc/heat /etc/placement \
            /var/log/nova /var/log/neutron /var/log/keystone

# 6. Remove stack user
sudo pkill -u stack 2>/dev/null || true
sudo userdel -f -r stack 2>/dev/null || true
sudo rm -f /etc/sudoers.d/stack

# 7. Remove apt packages
dpkg -l | grep -iE "nova|neutron|keystone|glance|cinder|openstack|oslo" | awk '{print $2}' | \
  xargs sudo apt purge -y 2>/dev/null || true
sudo apt autoremove -y

# 8. Clean up remaining systemd units
sudo systemctl list-units --all | grep -i devstack | awk '{print $1}' | while read unit; do
    sudo systemctl stop "$unit" 2>/dev/null || true
    sudo systemctl disable "$unit" 2>/dev/null || true
    sudo rm -f "/etc/systemd/system/$unit"
done

# 9. Remove openrc from .bashrc (if present)
sed -i '/source \/opt\/stack\/devstack\/openrc/d' ~/.bashrc
```

</details>

### Install DevStack
Note that depending on the OS version the installation of Openstack via DevStack might fails. The installation succeed after our tests on Debian 13 and Ubuntu 24.04 
```bash
# 1. Create stack user
sudo useradd -s /bin/bash -d /opt/stack -m stack
sudo chmod +x /opt/stack
echo "stack ALL=(ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/stack

# 2. Clone DevStack
sudo -u stack -i
git clone https://opendev.org/openstack/devstack
cd devstack

# 3. Create local.conf (replace 172.17.7.10 with your IP, eth0 with your interface)
cat > local.conf << 'EOF'
[[local|localrc]]
HOST_IP=172.17.7.10
ADMIN_PASSWORD=secret
DATABASE_PASSWORD=secret
RABBIT_PASSWORD=secret
SERVICE_PASSWORD=secret
PUBLIC_INTERFACE=eth0
disable_service tempest
EOF

# 4. Run installer (30–60 minutes)
./stack.sh

# 5. ONLY IF NEEDED – Fix DNS (prevents download failures)
sudo systemctl stop systemd-resolved
sudo systemctl disable systemd-resolved
sudo rm -f /etc/resolv.conf
sudo tee /etc/resolv.conf << 'EOF'
nameserver 8.8.8.8
nameserver 1.1.1.1
nameserver 172.17.7.1
EOF
sudo chattr +i /etc/resolv.conf
host github.com   # must resolve

```

### Upload Ubuntu image & collect UUIDs

```bash
source /opt/stack/devstack/openrc admin admin

wget https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img
openstack image create "Ubuntu-22.04" \
  --file jammy-server-cloudimg-amd64.img \
  --disk-format qcow2 \
  --container-format bare \
  --public

# Collect UUIDs for terraform.tfvars
source /opt/stack/devstack/openrc demo demo
openstack network list --internal -c ID -c Name    # → private_network_id
openstack image list -c ID -c Name -c Status       # → image_id

# Grant your regular user CLI access
echo "source /opt/stack/devstack/openrc demo demo" >> ~/.bashrc
source ~/.bashrc
openstack token issue   # verify