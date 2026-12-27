#!/bin/bash

# Installer for gnarly
#
# This script installs gnarly to a hidden directory in the user's home
# directory and adds lines to the user's .bashrc or .zshrc to source the
# gnarly script. Run it again to update gnarly to the latest release.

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

# Print the startup files that should source gnarly: the one for the user's login
# shell, whether or not it exists yet, and the one for the other shell if it does
find_startup_files() {
    local bashrc="$HOME/.bashrc"
    local zshrc="${ZDOTDIR:-$HOME}/.zshrc"

    case "${SHELL:-}" in
        */zsh)
            echo "$zshrc"
            if [ -f "$bashrc" ]; then echo "$bashrc"; fi
            ;;
        *)
            echo "$bashrc"
            if [ -f "$zshrc" ]; then echo "$zshrc"; fi
            ;;
    esac
}

# Add the gnarly configuration to a startup file, unless it's already there
add_to_startup_file() {
    local source_line="source \"\$HOME/.gnarly/gnarly.sh\""
    if [ -f "$1" ] && grep -qF "$source_line" "$1"; then
        return
    fi

    echo "Adding gnarly to $1..."
    cat >> "$1" << EOF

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

    local startup_file
    local startup_files=()
    while IFS= read -r startup_file; do
        startup_files+=("$startup_file")
        add_to_startup_file "$startup_file"
    done <<< "$(find_startup_files)"

    echo "Gnarly installed successfully!"
    echo
    echo "Please open a new terminal or run the following command to start using gnarly:"
    echo "  source ${startup_files[0]}"
    echo
    echo "gnarly runs the commands in a .gnarly.yml file only after you allow that file."
    echo "Run this once in each project, also if you used an older version there:"
    echo "  gnarly allow"
    echo
    echo "Be sure to set the GNARLY_PATH environment variable to include all paths"
    echo "under which you want gnarly to search for .gnarly.yml config files."
    echo
    echo "The installer sets it as follows, in which case gnarly will only find config"
    echo "files under your home directory:"
    echo "  export GNARLY_PATH=\$HOME"
    echo
    echo "You can add multiple paths separated by colons, e.g.:"
    echo "  export GNARLY_PATH=\"\$HOME:/some/other/path\""
}

install_gnarly
