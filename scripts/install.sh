#!/bin/bash

# Installer for gnarly
#
# This script installs gnarly to a hidden directory in the user's home
# directory and adds a line to the user's .bashrc to source the gnarly
# script.

set -e

# Configuration
GITHUB_REPO="kevtacular/gnarly"
INSTALL_DIR="$HOME/.gnarly"

# Find the latest version from GitHub releases
get_latest_release() {
    # Get all releases and extract the first (most recent) tag
    curl --silent "https://api.github.com/repos/$GITHUB_REPO/releases" | 
        grep '"tag_name":' |
        head -n 1 |
        sed -E 's/.*"v*([^"]+)".*/\1/'
}

# Install gnarly
install_gnarly() {
    # Check for yq dependency
    if ! command -v yq &> /dev/null; then
        echo "Error: yq is not on the PATH. Please install yq and add it to the PATH to continue."
        echo "For example: 'sudo apt install yq' on Ubuntu or Debian, or 'brew install yq' on macOS."
        exit 1
    fi

    local version
    version=$(get_latest_release)
    if [ -z "$version" ]; then
        echo "Error: Could not find the latest release of gnarly."
        exit 1
    fi

    echo "Installing gnarly version $version..."

    # Create the installation directory
    mkdir -p "$INSTALL_DIR"

    # Download the script, VERSION and LICENSE file
    curl -fsSL "https://raw.githubusercontent.com/$GITHUB_REPO/v$version/gnarly.sh" -o "$INSTALL_DIR/gnarly.sh"
    curl -fsSL "https://raw.githubusercontent.com/$GITHUB_REPO/v$version/VERSION" -o "$INSTALL_DIR/VERSION"
    curl -fsSL "https://raw.githubusercontent.com/$GITHUB_REPO/v$version/LICENSE" -o "$INSTALL_DIR/LICENSE"

    # Add sourcing to .bashrc if it's not already there
    local source_line="source \"\$HOME/.gnarly/gnarly.sh\""
    if ! grep -q "$source_line" "$HOME/.bashrc"; then
        echo "Adding gnarly to your .bashrc..."
        cat >> "$HOME/.bashrc" << EOF

# ================== Gnarly configuration ===================
# Allowed search paths for gnarly configuration files
# (Separate multiple paths with colons)
export GNARLY_PATH=\$HOME

# Source the gnarly script to make it available in your shell
$source_line

# Uncomment for a convenient gnarly alias
# alias g='gnarly'
# ===========================================================
EOF
    fi

    echo "Gnarly installed successfully!"
    echo
    echo "Please open a new terminal or run the following command to start using gnarly:"
    echo "  source ~/.bashrc"
    echo
    echo "Be sure to set the GNARLY_PATH environment variable to include all paths"
    echo "under which you want gnarly to search for .gnarly.yml config files."
    echo
    echo "The following setting has been added to your .bashrc, in which case gnarly"
    echo "will only find gnarly config files under your home directory:"
    echo "  export GNARLY_PATH=\$HOME"
    echo
    echo "You can add multiple paths separated by colons, e.g.:"
    echo "  export GNARLY_PATH=\"\$HOME:/some/other/path\""
}

install_gnarly
