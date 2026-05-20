Connect to OpenStack and create a small virtual machine using a specific image, hardware type, SSH key, and network.

# Verify Openstack setup 
Follow the instructions to install devstack [here](https://docs.openstack.org/devstack/latest/)

## Step 1: Find where DevStack actually is

Switch to the `stack` user:

```bash
sudo -i -u stack
```

Then run:

```bash
pwd
```
!!! find / -name local.conf 2>/dev/null

You should see something like:

```
/opt/stack
```

***

### Locate the *openrc* file


```bash
find / -name openrc 2>/dev/null
```

This will show the correct path, e.g.:

```
/opt/stack/data/devstack/openrc
```

***

## Step 2: Use the correct path

Once you find it, go back to your prefered user and run:

```bash
source <CORRECT_PATH>/openrc admin admin
```

For example:

```bash
source /opt/stack/data/devstack/openrc admin admin
```

***

## Step 3: Test

```bash
openstack service list
openstack hypervisor list
```

***

### Important detail

If you cannot access the path as `junior` (permission denied), fix it like this:

```bash
sudo chmod -R o+rx /opt/stack
```

OR simply always run OpenStack commands as `stack`:

```bash
sudo -i -u stack
source ~/devstack/openrc admin admin
```

***

## Step 4: Make it easy 

Once you find the correct path, add it to your prefered user:

```bash
echo "source /opt/stack/data/devstack/openrc admin admin" >> ~/.bashrc
source ~/.bashrc
```
# Execute code

## Create a keypair if not already
```bash
openstack keypair create mykey > mykey.pem
chmod 600 mykey.pem
```

This did two things:
1. Stored public key in OpenStack

2. Saved private key on your machine, File: mykey.pem



```bash
tofu init
```

Then run:

```bash
tofu plan
```

Run:

```bash
tofu apply
```

Then:

```bash
openstack server list
```

You’ll see your VM




