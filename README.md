# Linux User Management Script

An interactive and robust script to securely add and configure a new system user on major Linux distributions.

## Features

- Interactive prompts for all actions.
- Creates a new user with a home directory and bash shell.
- Sets a user-provided password or disables password login.
- Grants passwordless `sudo` privileges by adding the user to the `sudo` or `wheel` group.
- Automatically configures the `~/.ssh` directory and adds public keys by direct paste or by fetching from a GitHub username.
- Adds the user to the `docker` group for passwordless Docker access.

## Installation

```bash
git clone https://github.com/chminu/linux-add-user.git
cd linux-add-user
sudo make install
```

## Usage

### Recommended (After Installation)

Once installed, you can run the command from anywhere in your system:

```bash
sudo add-user
```

### Direct Execution (Without Installation)

If you prefer not to install the script system-wide, you can run it directly from the repository folder:

```bash
sudo ./add-user.sh
```

or
```bash
sudo bash add-user.sh
```

## Uninstallation

If you installed the script using make install, you can easily remove it:

```bash
sudo make uninstall
```