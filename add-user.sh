#!/usr/bin/env bash

################################################################################
# Script Name:   add-user.sh
# Description:   An interactive and robust script to securely add and configure
#                a new system user on major Linux distributions.
#
# Author:        Minu
# Version:       1.0.0
# Last Modified: October 7, 2025
#
# Usage:
#                Recommended (Installation):
#                  1. Clone the repository (https://github.com/chminu/linux-add-user.git)
#                     and run 'sudo make install'.
#                  2. Execute 'sudo add-user'.
#
#                Direct Execution:
#                  sudo ./add-user.sh
#                  sudo bash add-user.sh
#
#                For detailed instructions, see the README.md file.
#
# Note:
#                This script is designed to be idempotent and safe. It performs
#                checks before making changes and attempts to roll back on
#                critical failures (e.g., by running 'userdel').
#
################################################################################

set -Eeuo pipefail

# --- Cleanup function ---
cleanup() {
    if [[ -n "${username:-}" && "${user_created:-false}" == "true" ]]; then
        echo
        log_info "An error occurred. Attempting to roll back changes..."
        
        if id "$username" >/dev/null 2>&1; then
            local sudoers_file="/etc/sudoers.d/${username}"
            if [[ -f "$sudoers_file" ]]; then
                rm -f "$sudoers_file"
                log_info "Removed sudoers file: $sudoers_file"
            fi
            
            if userdel -r "$username" >/dev/null 2>&1 || true; then
                log_success "Successfully rolled back and removed user \"$username\"."
            else
                log_error "Automatic rollback failed. Please remove user \"$username\" manually."
            fi
        fi
    fi
}

# --- Ctrl+C handler ---
trap_ctrl_c() {
    echo
    log_error "Script interrupted by user (Ctrl+C)."
    cleanup
    exit 130
}

trap 'rc=$?; \
      printf "\n%b[FAIL]%b command \"%s\" exited with %d at %s:%d\n" "\e[31m" "\e[0m" "$BASH_COMMAND" "$rc" "${BASH_SOURCE[0]}" "$LINENO" >&2; \
      cleanup; \
      exit $rc' ERR

tmp_files=()
trap '[[ ${#tmp_files[@]} -gt 0 ]] && rm -f "${tmp_files[@]}"' EXIT

trap trap_ctrl_c INT

# Color output helpers
RED="\e[31m"
GREEN="\e[32m"
YELLOW="\e[33m"
RESET="\e[0m"

# --- Logging functions ---
log_success() {
    printf "%b[SUCCESS]%b %s\n" "${GREEN}" "${RESET}" "$*"
}
log_error() {
    printf "%b[ERROR]%b %s\n" "${RED}" "${RESET}" "$*" >&2
}
log_fail() {
    local cmd="$1"
    local output="$2"
    printf "%b[FAIL]%b Failed to execute command:\n" "${RED}" "${RESET}" >&2
    printf "  %s\n" "Command: ${cmd}" >&2
    printf "  %s\n" "Output:  ${output}" >&2
}
log_warning() {
    printf "%b[WARNING]%b %s\n" "${YELLOW}" "${RESET}" "$*" >&2
}
log_info() {
    printf "  %s\n" "$*"
}

# --- Core Functions ---
usage() {
    local script_name
    script_name=$(basename "$0")
    cat <<EOF
Usage: sudo $script_name [options]

Interactive script to add a system user and configure password, sudo, and SSH keys.

Options:
  -h, --help    Show this help and exit

Prompts show defaults in brackets: [y/N] or [Y/n].
EOF
}

ask() {
    local prompt="$1"
    local default="${2:-N}"
    local response

    if [[ "$default" =~ ^[Yy]$ ]]; then
        prompt="$prompt [Y/n]: "
    else
        prompt="$prompt [y/N]: "
    fi

    while true; do
        read -r -p "$prompt" response
        response=${response:-$default}
        response=${response,,}

        case "$response" in
            y|yes) return 0 ;;
            n|no) return 1 ;;
            *) echo "Please answer [y|yes|n|no]." ;;
        esac
    done
}

# Initialize flags
user_created=false
password_set=false
sudo_granted=false
ssh_added=false
docker_added=false

# --- Main Script ---
# 0. Handle command-line options
if [[ $# -gt 0 ]]; then
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            usage
            exit 1
            ;;
    esac
fi

# 1. Check root
if [[ $(id -u) -ne 0 ]]; then
    log_error "This script must be run as root."
    exit 1
fi

# 2. Username input & Validation
read -r -p "Enter new username: " username

echo "Validating username..."
if ! [[ "$username" =~ ^[a-z][a-z0-9_-]{0,31}$ ]]; then
    log_error "Invalid username format. Must start with lowercase letter, contain letters/numbers/_/- , max 32 chars."
    exit 2
fi
if id "$username" >/dev/null 2>&1; then
    log_error "User \"$username\" already exists."
    exit 3
fi

# 3. Add user
echo "Creating user \"$username\"..."
cmd_str="useradd -m -s /bin/bash $username"
output=$(useradd -m -s /bin/bash "$username" 2>&1)
if [[ $? -eq 0 ]]; then
    log_success "User \"$username\" has been added."
    user_created=true
else
    log_fail "$cmd_str" "$output"
    exit 4
fi

# 4. Password
if ask "Set a password for \"$username\"?" "N"; then
    read -rs -p "Enter the new password (leave empty to cancel): " pw_input
    echo

    if [[ -n "$pw_input" ]]; then
        echo "Setting password..."
        cmd_str="printf \"$username:****\" | chpasswd"
        output=$(printf "%s:%s\n" "$username" "$pw_input" | chpasswd 2>&1)
        if [[ $? -eq 0 ]]; then
            password_set=true
            log_success "Password set for \"$username\"."
        else
            log_fail "$cmd_str" "$output"
            exit 5
        fi
    fi
fi

if ! $password_set; then
    echo "Disabling password login..."
    cmd_str="usermod -p '*' $username"
    output=$(usermod -p '*' "$username" 2>&1)
    if [[ $? -eq 0 ]]; then
        log_success "Password login disabled for \"$username\"."
    else
        log_warning "Failed to disable password."
        log_info "Command: $cmd_str"
        log_info "Output:  $output"
    fi
fi

# 5. Sudo
if ask "Grant sudo privilege to \"$username\"?" "Y"; then
    echo "Configuring sudo privileges..."
    SUDO_GROUP=""
    if getent group sudo >/dev/null; then
        SUDO_GROUP="sudo"
    elif getent group wheel >/dev/null; then
        SUDO_GROUP="wheel"
    else
        log_error "Could not find sudo or wheel group."
        exit 6
    fi
    
    cmd_str="usermod -aG $SUDO_GROUP $username"
    output=$(usermod -aG "$SUDO_GROUP" "$username" 2>&1)
    if [[ $? -eq 0 ]]; then
        log_info "Added \"$username\" to the $SUDO_GROUP group."
        sudoers_file="/etc/sudoers.d/${username}"
        printf "%s ALL=(ALL) NOPASSWD: ALL\n" "$username" > "$sudoers_file"
        chmod 440 "$sudoers_file"
        
        cmd_visudo="visudo -cf $sudoers_file"
        output_visudo=$(visudo -cf "$sudoers_file" 2>&1)
        if [[ $? -eq 0 ]]; then
            sudo_granted=true
            log_success "Passwordless sudo configured."
        else
            log_fail "$cmd_visudo" "$output_visudo"
            exit 7
        fi
    else
        log_fail "$cmd_str" "$output"
        exit 8
    fi
fi

# 6. SSH Key
if ask "Add SSH key for \"$username\"?" "Y"; then
    SSH_DIR="/home/${username}/.ssh"
    AUTH_FILE="${SSH_DIR}/authorized_keys"
    
    echo "Configuring SSH directory..."
    mkdir -p "$SSH_DIR"
    chmod 700 "$SSH_DIR"
    chown "$username":"$username" "$SSH_DIR"
    log_success "SSH directory (~/.ssh) configured."

    while true; do
        echo
        echo "Choose SSH key addition method:"
        echo "  1) Paste key directly (default)"
        echo "  2) Fetch from GitHub username"
        echo "  3) Cancel SSH key setup"

        read -r -p "Select 1, 2, or 3 [1]: " key_method
        key_method=${key_method:-1}

        case "$key_method" in
            1)
                echo "Paste public key(s), then press Enter on an empty line to finish:"
                keys=""
                while IFS= read -r line; do
                    [[ -z "$line" ]] && break
                    keys+="${line}"$'\n'
                done
                if [[ -z "$keys" ]]; then
                    log_warning "No key provided. Returning to selection."
                    continue
                else
                    printf "%s" "$keys" >> "$AUTH_FILE"
                    chmod 600 "$AUTH_FILE"
                    chown "$username":"$username" "$AUTH_FILE"
                    ssh_added=true
                    log_success "Pasted SSH key(s) added."
                    break
                fi
                ;;
            2)
                read -r -p "Enter GitHub username: " ghuser
                if ! command -v curl >/dev/null 2>&1; then
                    log_info "curl not found. Attempting to install..."
                    if command -v apt-get >/dev/null 2>&1; then
                        apt-get -y update >/dev/null && apt-get install -y curl
                    elif command -v yum >/dev/null 2>&1; then
                        yum install -y curl
                    elif command -v dnf >/dev/null 2>&1; then
                        dnf install -y curl
                    else
                        log_error "No supported package manager found. Please install curl manually."
                        continue
                    fi

                    if ! command -v curl >/dev/null 2>&1; then
                        log_error "Failed to install curl. Please install it manually."
                        continue
                    else
                        log_success "curl installed successfully."
                    fi
                fi

                tmp_keys_file=$(mktemp)
                tmp_files+=("$tmp_keys_file")
                err_file=$(mktemp)
                tmp_files+=("$err_file")
                
                echo "Fetching keys from GitHub for user \"$ghuser\"..."
                cmd_str="curl https://github.com/${ghuser}.keys"
                if ! curl -fsSL "https://github.com/${ghuser}.keys" -o "$tmp_keys_file" 2> "$err_file"; then
                    output=$(<"$err_file")
                    
                    log_warning "Failed to fetch keys from GitHub."
                    log_info "Command:   $cmd_str"
                    log_info "Output:    $output"
                    continue
                fi

                if [[ -s "$tmp_keys_file" ]]; then
                    cat "$tmp_keys_file" >> "$AUTH_FILE"
                    chmod 600 "$AUTH_FILE"
                    chown "$username":"$username" "$AUTH_FILE"
                    ssh_added=true
                    log_success "SSH keys added from GitHub."
                    break
                else
                    log_warning "No keys found for GitHub user \"$ghuser\". The user may not have public keys."
                    continue
                fi
                ;;
            3)
                log_info "SSH key setup canceled."
                break
                ;;
            *)
                log_warning "Invalid selection. Please enter 1, 2, or 3."
                ;;
        esac
    done
fi

# 7. Docker
if ask "Add user to the docker group?" "Y"; then
    echo "Configuring Docker group..."
    if ! getent group docker >/dev/null; then
        log_info "Docker group not found. Creating..."
        cmd_str="groupadd docker"
        output=$(groupadd docker 2>&1)
        rc=$?
        if [[ $rc -eq 0 ]]; then
            log_success "Group 'docker' created."
        elif [[ $output == *"already exists"* ]]; then
            log_info "Group 'docker' already exists. No action needed."
        else
            log_warning "Failed to create 'docker' group."
            log_info "Command: $cmd_str"
            log_info "Output:  $output"
        fi
    fi

    if getent group docker >/dev/null; then
        cmd_str="usermod -aG docker $username"
        output=$(usermod -aG docker "$username" 2>&1)
        if [[ $? -eq 0 ]]; then
            docker_added=true
            log_success "User \"$username\" added to the docker group."
        else
            log_warning "Failed to add user to docker group."
            log_info "Command: $cmd_str"
            log_info "Output:  $output"
        fi
    fi
fi

# 8. Summary
echo
echo "===== User Setup Summary ====="
log_info "User:           $username"
log_info "Password:       $([ "$password_set" = true ] && echo "Set" || echo "Disabled")"
log_info "Sudo:           $([ "$sudo_granted" = true ] && echo "Granted (passwordless)" || echo "Not granted")"
log_info "SSH Key:        $([ "$ssh_added" = true ] && echo "Added" || echo "Not added")"
log_info "Docker Group:   $([ "$docker_added" = true ] && echo "Added" || echo "Not added")"
echo "=============================="