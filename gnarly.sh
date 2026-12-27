#!/bin/bash

# Overridable Settings
if [ -z "${GNARLY_DEBUG+x}" ]; then
    GNARLY_DEBUG=${GNARLY_DEBUG:-0}
fi

if [ -z "${GNARLY_FILENAME+x}" ]; then
    GNARLY_FILENAME=".gnarly.yml"
fi

if [ -z "${GNARLY_PATH+x}" ]; then
    GNARLY_PATH="$HOME"
fi

# Fixed Settings - do not override these outside of gnarly.sh
if [ -z "${GNARLY_HOME+x}" ]; then
    GNARLY_HOME=$(dirname "$(realpath "${BASH_SOURCE[0]}")")
    readonly GNARLY_HOME
fi

# Error codes
if [ -z "${E_SUCCESS+x}" ]; then
    readonly E_SUCCESS=0
fi

if [ -z "${E_COMMAND_NOT_FOUND+x}" ]; then
    readonly E_COMMAND_NOT_FOUND=127
fi

if [ -z "${E_INVALID_ARGS+x}" ]; then
    readonly E_INVALID_ARGS=1
fi

if [ -z "${E_CONFIG_NOT_FOUND+x}" ]; then
    readonly E_CONFIG_NOT_FOUND=2
fi

if [ -z "${E_YQ_NOT_FOUND+x}" ]; then
    readonly E_YQ_NOT_FOUND=3
fi

if [ -z "${E_CONFIG_UNREADABLE+x}" ]; then
    readonly E_CONFIG_UNREADABLE=4
fi

# Debug logging
_gdebug() {
    if [ "$GNARLY_DEBUG" != 0 ]; then
        echo "[DEBUG] $*" >&2
    fi
}

# Error logging
_gerror() {
    echo "[ERROR] $*" >&2
}

# Check if yq is installed and available
_gnarly_check_yq() {
    if ! command -v yq >/dev/null 2>&1; then
        _gerror "yq is required but not found in PATH"
        return $E_YQ_NOT_FOUND
    fi
    return $E_SUCCESS
}

# Query the active config file with whichever yq is installed. Two unrelated
# tools share that name, and they have different query languages:
#
#   - https://github.com/mikefarah/yq (Homebrew, snap, GitHub releases)
#   - https://github.com/kislyuk/yq (apt on Ubuntu and Debian, pip), a wrapper
#     around jq
#
# $1 is the query for the first, and $2 is the same query for the second.
# The file is piped in because the snap package can't open hidden files itself.
_gnarly_yq() {
    local yq_version
    yq_version=$(yq --version 2>&1)
    _gdebug "yq version: $yq_version"

    case "$yq_version" in
        "yq version "[1-3].*)
            _gerror "gnarly needs version 4 of yq, but found '$yq_version'"
            return $E_CONFIG_UNREADABLE
            ;;
        *mikefarah* | "yq version "*)
            cat "$GNARLY_CFG_FILE" | yq eval "$1" -
            ;;
        *)
            cat "$GNARLY_CFG_FILE" | yq -r "$2"
            ;;
    esac || {
        _gerror "yq could not read $GNARLY_CFG_FILE"
        return $E_CONFIG_UNREADABLE
    }
}

# Look up a command in the active config file. Prints its argument names on the
# first line, separated by commas, and its script on the lines after that.
_gnarly_lookup() {
    # A name with a quote or backslash can't be put in a query safely
    case "$1" in
        *[\"\\]*) return $E_COMMAND_NOT_FOUND ;;
    esac

    local entry=".commands[\"$1\"]"
    local definition
    definition=$(_gnarly_yq \
        "(($entry | select(tag == \"!!map\") | .args | select(tag == \"!!seq\") | [.[]] | join(\",\")) // \"\"),
         (($entry | select(tag == \"!!map\") | .script) // ($entry | select(tag != \"!!map\")) // \"\")" \
        "$entry | if type == \"object\"
            then ([.args | arrays | .[] | tostring] | join(\",\")), (.script // \"\")
            else \"\", (. // \"\")
            end") || return $?

    # $(...) drops trailing newlines, so one line means that there is no script
    case "$definition" in
        *$'\n'*) printf '%s\n' "$definition" ;;
        *) return $E_COMMAND_NOT_FOUND ;;
    esac
}

# Find the nearest gnarly config file by traversing up the directory tree
_gnarly_find_cfg_file() {
    local dir
    dir=$(realpath "$PWD")

    while [ -n "$dir" ]; do
        local in_gnarly_path=0
        local path
        local paths
        IFS=':' read -ra paths <<< "$GNARLY_PATH"
        for path in "${paths[@]}"; do
            # expand path using eval to allow for ~ and env vars that are not yet expanded
            path=$(eval echo "$path")
            if [[ "$dir" == "$path"* ]]; then
                in_gnarly_path=1
                break
            fi
        done

        if [ "$in_gnarly_path" -eq 0 ]; then
            break
        fi

        local cfg_file="$dir/$GNARLY_FILENAME"
        if [ -f "$cfg_file" ]; then
            GNARLY_CFG_DIR=$dir
            GNARLY_CFG_FILE=$cfg_file
            _gdebug "GNARLY_CFG_DIR=$GNARLY_CFG_DIR"
            _gdebug "GNARLY_CFG_FILE=$GNARLY_CFG_FILE"
            return $E_SUCCESS
        fi
        dir=${dir%/*}
    done

    GNARLY_CFG_FILE=""
    GNARLY_CFG_DIR=""
    return $E_CONFIG_NOT_FOUND
}

# Assign command arguments to the names listed in the config
_gnarly_validate_args() {
    local cmd=$1
    local names
    IFS=',' read -ra names <<< "$2"
    shift 2
    
    local arg
    for arg in "${names[@]}"; do
        if ! [[ "$arg" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]]; then
            _gerror "Invalid argument name '$arg' for command '$cmd'"
            return $E_INVALID_ARGS
        fi
        
        if [ $# -eq 0 ]; then
            _gerror "Missing required argument '$arg' for command '$cmd'"
            return $E_INVALID_ARGS
        fi
        eval "$arg=$1"
        _gdebug "Setting argument $arg=$1"
        shift
    done
    
    return $E_SUCCESS
}

# Execute a gnarly command
_gnarly_command() {
    local cmd=""
    local gcommand=$1
    shift
    
    _gnarly_find_cfg_file || {
        _gdebug "No gnarly configuration found"
        _gdebug "--- end handler ---"
        return $E_CONFIG_NOT_FOUND
    }
    
    local definition
    definition=$(_gnarly_lookup "$gcommand") || return $E_COMMAND_NOT_FOUND
    cmd=${definition#*$'\n'}
    
    # Validate arguments if present
    _gnarly_validate_args "$gcommand" "${definition%%$'\n'*}" "$@" || return $?
    
    _gdebug "Executing command: $cmd"
    eval "$cmd"
}

# How gnarly handles commands that are not found in its configuration
command_not_found_fallback() {
    if [ -x "/usr/lib/command-not-found" ]; then
        /usr/lib/command-not-found "$@"
    else
        echo "$1: command not found"
    fi
}

# Command not found handler - this is gnarly's main entry point for handling commands that are not found by bash
command_not_found_handle() {
    local status
    _gdebug "--- begin handler ---"
    
    # Prevent infinite recursion
    if (( ! IN_CNFH++ )); then
        _gnarly_check_yq || {
            status=$E_YQ_NOT_FOUND
            _gdebug "--- end handler ---"
            return $status
        }
        _gnarly_command "$@"
        status=$?
        if [ "$status" -eq "$E_CONFIG_NOT_FOUND" ] || [ "$status" -eq "$E_COMMAND_NOT_FOUND" ]; then
            command_not_found_fallback "$@"
        fi
        (( IN_CNFH-- ))
        _gdebug "--- end handler ---"
        return $status
    else
        (( IN_CNFH-- ))
        status=$E_COMMAND_NOT_FOUND
        _gdebug "--- end handler ---"
        return $status
    fi
}

# List available commands
_gnarly_verbose() {
    if [ ! -f "$GNARLY_CFG_FILE" ]; then
        _gerror "No gnarly configuration found"
        return $E_CONFIG_NOT_FOUND
    fi
    
    _gnarly_yq \
        '.commands | to_entries() | .[] | ((select(.value.script == null) | .key + ": " + (.value | split("\n") | .[0])), (select(.value.script != null) | .key + ": [script]"))' \
        '(.commands // {}) | to_entries[] | .key + ": " +
            (if (.value | type) == "object" then "[script]" else (.value | tostring | split("\n")[0]) end)' |
        sort
}

# Initialize a new gnarly configuration
_gnarly_init() {
    if [ -f "$GNARLY_FILENAME" ]; then
        _gerror "File $GNARLY_FILENAME already exists"
        return $E_INVALID_ARGS
    fi
    
    echo "Creating $GNARLY_FILENAME"
    cat << EOF > "$GNARLY_FILENAME"
# =============================================================================
# List your gnarly commands in one of the following formats:
#
# 1. Simple command
# 
#    commands:
#      gecho: echo "gecko"
#
# 2. Command with script and optional arguments
#
#    commands:
#      showfs:
#        args:
#          - G_FILE
#        script: |
#          echo "=== File System Info ==="
#          df -h --output \$G_FILE
#
# =============================================================================
commands:
  gecho: echo "gecko"
EOF
}

# Show command definition
_gnarly_show() {
    local cmd=$1
    local cmd_def
    
    if [ ! -f "$GNARLY_CFG_FILE" ]; then
        _gerror "No gnarly configuration found"
        return $E_CONFIG_NOT_FOUND
    fi
    
    _gnarly_lookup "$cmd" >/dev/null || {
        local status=$?
        [ "$status" -eq "$E_COMMAND_NOT_FOUND" ] && _gerror "Command not found: $cmd"
        return "$status"
    }
    
    # The second query prints YAML in the same style as the first
    cmd_def=$(_gnarly_yq \
        ".commands[\"$cmd\"]" \
        ".commands[\"$cmd\"] | if type != \"object\" then . else
            to_entries[] | .key as \$key | .value |
            if type == \"array\" then \"\\(\$key):\", (.[] | \"  - \\(.)\")
            elif type == \"string\" and contains(\"\\n\")
                then \"\\(\$key): |\", (rtrimstr(\"\\n\") | split(\"\\n\")[] | \"  \" + .)
            else \"\\(\$key): \\(.)\" end
        end") || return $?
    
    echo "$cmd_def"
}

# Display help message
_gnarly_help() {
    cat << EOF
Usage: gnarly [OPTION] [COMMAND]

Gnarly is a tool for managing project-specific shell aliases defined in YAML files.

Options:
  -v, --verbose   List all available commands with descriptions
  --version       Show gnarly version
  -h, --help      Display this help message

Commands:
  init            Initialize the current directory with a .gnarly.yml file
  show <command>  Show the definition of a specific gnarly command

If no command or option is provided, gnarly will list all available commands.

Examples:
  gnarly
  gnarly init
  gnarly show mycommand
  gnarly -v
  gnarly --version
  gnarly -h
  gnarly --help
EOF
}

# Main gnarly command
gnarly() {
    _gnarly_find_cfg_file
    
    case "$1" in
        --version)
            local version
            version=$(cat "$GNARLY_HOME/VERSION")
            echo "gnarly (https://github.com/kevtacular/gnarly) version v$version"
            ;;
        -v|--verbose)
            _gnarly_verbose
            ;;
        init)
            _gnarly_init
            ;;
        show)
            if [ $# -lt 2 ]; then
                _gerror "Usage: gnarly show <command>"
                return $E_INVALID_ARGS
            fi
            _gnarly_show "$2"
            ;;
        -h|--help)
            _gnarly_help
            ;;
        "")
            if [ -f "$GNARLY_CFG_FILE" ]; then
                _gnarly_yq '.commands.* | key' '(.commands // {}) | keys_unsorted[]'
            else
                _gerror "No gnarly commands found"
                return $E_CONFIG_NOT_FOUND
            fi
            ;;
        *)
            _gerror "Usage: gnarly [init | show <command> | --verbose | --version | --help]"
            return $E_INVALID_ARGS
    esac
}
