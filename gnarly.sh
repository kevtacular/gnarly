#!/bin/bash

# Source this file from .bashrc or .zshrc.
#
# The code is bash. In zsh, the first part below defines the "gnarly" command
# and zsh's command-not-found handler, and both of them run this file in bash.
# That way a .gnarly.yml file works the same for everyone who uses it, whichever
# shell they type in.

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

if [ -n "${ZSH_VERSION-}" ]; then
    # shellcheck disable=SC2296,SC2298  # zsh for "the directory of this file, with symlinks resolved"
    GNARLY_HOME=${${(%):-%x}:A:h}

    # Keep a handler that the shell already had, for commands that aren't gnarly's
    if (( ${+functions[command_not_found_handler]} )) &&
        [[ "${functions[command_not_found_handler]}" != *_gnarly_* ]]; then
        # shellcheck disable=SC2154
        functions[_gnarly_previous_handler]=${functions[command_not_found_handler]}
    fi

    _gnarly_in_bash() {
        if (( ! ${+commands[bash]} )); then
            echo "[ERROR] gnarly needs bash, but it is not in PATH" >&2
            return 127
        fi
        GNARLY_DEBUG=$GNARLY_DEBUG GNARLY_FILENAME=$GNARLY_FILENAME GNARLY_PATH=$GNARLY_PATH \
            command bash "$GNARLY_HOME/gnarly.sh" "$@"
    }

    gnarly() {
        _gnarly_in_bash "$@"
    }

    command_not_found_handler() {
        local definition
        if definition=$(_gnarly_in_bash --lookup "$1"); then
            _gnarly_in_bash --run-definition "$definition" "$@"
        elif (( ${+functions[_gnarly_previous_handler]} )); then
            _gnarly_previous_handler "$@"
        else
            echo "zsh: command not found: $1" >&2
            return 127
        fi
    }

    return
fi

# Everything from here on runs only in bash

# Fixed Settings - do not override these outside of gnarly.sh
if [ -z "${GNARLY_HOME+x}" ]; then
    # realpath follows a symlinked gnarly.sh. macOS versions before 13 don't have it.
    GNARLY_HOME=$(realpath "${BASH_SOURCE[0]}" 2>/dev/null || echo "${BASH_SOURCE[0]}")
    GNARLY_HOME=$(cd -P "$(dirname "$GNARLY_HOME")" && pwd)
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

if [ -z "${E_NOT_ALLOWED+x}" ]; then
    readonly E_NOT_ALLOWED=126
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
    _gnarly_check_yq || return $?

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

# Expand a leading ~ and any $VAR or ${VAR} in a GNARLY_PATH entry. They are
# still there if the value was quoted when it was set.
_gnarly_expand_path() {
    local rest=$1
    local expanded=""
    local name
    local variable='\$\{?([a-zA-Z_][a-zA-Z0-9_]*)\}?'

    # shellcheck disable=SC2088  # these are meant to match a literal ~
    case "$rest" in
        "~" | "~/"*) rest=$HOME${rest#\~} ;;
    esac

    while [[ "$rest" =~ $variable ]]; do
        name=${BASH_REMATCH[1]}
        expanded+=${rest%%"${BASH_REMATCH[0]}"*}${!name}
        rest=${rest#*"${BASH_REMATCH[0]}"}
    done
    printf '%s\n' "$expanded$rest"
}

# Print the full path of a directory with symlinks resolved. Fails if it
# doesn't exist.
_gnarly_real_dir() {
    (CDPATH='' cd -P -- "$1" 2>/dev/null && pwd)
}

# Find the nearest gnarly config file by traversing up the directory tree
_gnarly_find_cfg_file() {
    GNARLY_CFG_FILE=""
    GNARLY_CFG_DIR=""

    local entry
    local entries
    local allowed=()
    IFS=':' read -ra entries <<< "$GNARLY_PATH"
    for entry in "${entries[@]}"; do
        [ -n "$entry" ] || continue
        entry=$(_gnarly_real_dir "$(_gnarly_expand_path "$entry")") || continue
        allowed+=("$entry")
    done

    local dir
    dir=$(_gnarly_real_dir .)
    while [ -n "$dir" ]; do
        local in_gnarly_path=0
        for entry in "${allowed[@]}"; do
            # Compare whole directory names, so that /home/me doesn't allow /home/me2
            if [[ "$dir/" == "${entry%/}/"* ]]; then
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

    _gdebug "No gnarly configuration found"
    return $E_CONFIG_NOT_FOUND
}

# Where the approved copy of the active config file is kept. Comparing the file
# with a copy shows whether it has changed, and lets the user see how.
_gnarly_allowed_copy() {
    printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/gnarly/allowed$GNARLY_CFG_FILE"
}

# Did the user approve the active config file, as it is now? If not, say how to.
_gnarly_check_allowed() {
    local copy
    copy=$(_gnarly_allowed_copy)

    # Only shell builtins here, because a missing program would call the hook again
    if [ ! -f "$copy" ]; then
        _gerror "'$1' was not run, because you haven't allowed $GNARLY_CFG_FILE"
        _gerror "Read that file first. If you trust it, run: gnarly allow"
        return $E_NOT_ALLOWED
    elif [ "$(< "$copy")" != "$(< "$GNARLY_CFG_FILE")" ]; then
        _gerror "'$1' was not run, because $GNARLY_CFG_FILE has changed since you allowed it"
        _gerror "To see the changes, run: $(printf 'diff %q %q' "$copy" "$GNARLY_CFG_FILE")"
        _gerror "If you trust them, run: gnarly allow"
        return $E_NOT_ALLOWED
    fi
}

# Approve the active config file as it is now
_gnarly_allow() {
    if [ ! -f "$GNARLY_CFG_FILE" ]; then
        _gerror "No gnarly configuration found"
        return $E_CONFIG_NOT_FOUND
    fi

    local copy
    copy=$(_gnarly_allowed_copy)
    if ! (umask 077 && mkdir -p "${copy%/*}" && cat "$GNARLY_CFG_FILE" > "$copy"); then
        _gerror "Could not write $copy"
        return $E_INVALID_ARGS
    fi
    echo "Allowed $GNARLY_CFG_FILE"
}

# Take back the approval of the active config file
_gnarly_deny() {
    if [ ! -f "$GNARLY_CFG_FILE" ]; then
        _gerror "No gnarly configuration found"
        return $E_CONFIG_NOT_FOUND
    fi

    rm -f "$(_gnarly_allowed_copy)" || return $E_INVALID_ARGS
    echo "No longer allowed: $GNARLY_CFG_FILE"
}

# Run a command. $1 is its definition, as printed by _gnarly_lookup, $2 is its
# name, and the rest are its arguments.
#
# Scripts see the variables of the function that runs them, and an argument can
# have any name, so the variables here have names that a script won't use.
_gnarly_run() {
    local _gnarly_script=${1#*$'\n'}
    local _gnarly_names
    local _gnarly_i
    IFS=',' read -ra _gnarly_names <<< "${1%%$'\n'*}"
    shift

    for (( _gnarly_i = 0; _gnarly_i < ${#_gnarly_names[@]}; _gnarly_i++ )); do
        if ! [[ "${_gnarly_names[_gnarly_i]}" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]]; then
            _gerror "Invalid argument name '${_gnarly_names[_gnarly_i]}' for command '$1'"
            return $E_INVALID_ARGS
        fi
        
        if [ "$(( $# - 1 ))" -le "$_gnarly_i" ]; then
            _gerror "Missing required argument '${_gnarly_names[_gnarly_i]}' for command '$1'"
            return $E_INVALID_ARGS
        fi
        _gdebug "Setting argument ${_gnarly_names[_gnarly_i]}=${*:_gnarly_i+2:1}"
        printf -v "${_gnarly_names[_gnarly_i]}" '%s' "${@:_gnarly_i+2:1}"
    done
    shift

    # Scripts can use $1, $2 and "$@" as well as the names
    _gdebug "Executing command: $_gnarly_script"
    eval "$_gnarly_script"
}

# Start a command, with the same parameters as _gnarly_run, if the user allowed
# its config file. Every command starts here. Also note that it's running, so
# that it can't call itself forever.
_gnarly_start() {
    _gnarly_check_allowed "$2" || return $?
    _GNARLY_RUNNING+="|$GNARLY_CFG_FILE:$2|"
    [ "${BASH_VERSINFO[0]}" -ge 4 ] || _gnarly_define_commands
    _gnarly_run "$@"
}

# Is the named command of the active config file already running?
_gnarly_is_running() {
    [[ "${_GNARLY_RUNNING-}" == *"|$GNARLY_CFG_FILE:$1|"* ]]
}

# If the shell already had a command-not-found handler, such as the one on
# Ubuntu that suggests packages, keep it for the commands that aren't gnarly's.
if declare -F command_not_found_handle >/dev/null &&
    [[ "$(declare -f command_not_found_handle)" != *_gnarly_* ]]; then
    eval "_gnarly_previous_handler() $(declare -f command_not_found_handle | tail -n +2)"
fi

# How gnarly handles commands that are not found in its configuration
command_not_found_fallback() {
    if declare -F _gnarly_previous_handler >/dev/null; then
        _gnarly_previous_handler "$@"
    elif [ -x "/usr/lib/command-not-found" ]; then
        /usr/lib/command-not-found -- "$1"
    else
        echo "$1: command not found" >&2
        return $E_COMMAND_NOT_FOUND
    fi
}

# Command not found handler - this is gnarly's main entry point for handling commands that are not found by bash
# (bash runs it in a subshell, so nothing here changes the user's shell)
command_not_found_handle() {
    local _gnarly_definition
    
    # A command that is already running is not looked up again, so that
    # "deploy: deploy --prod" fails instead of calling itself forever
    if _gnarly_find_cfg_file &&
        ! _gnarly_is_running "$1" &&
        _gnarly_definition=$(_gnarly_lookup "$1"); then
        _gnarly_start "$_gnarly_definition" "$@"
    else
        command_not_found_fallback "$@"
    fi
}

# List available commands
_gnarly_verbose() {
    if [ ! -f "$GNARLY_CFG_FILE" ]; then
        _gerror "No gnarly configuration found"
        return $E_CONFIG_NOT_FOUND
    fi
    
    _gnarly_yq \
        '.commands | to_entries() | .[] | ((select(.value.script == null) | .key + ": " + (.value | split("\n") | .[0])), (select(.value.script != null) | .key + ": " + ((.value.description // "[script]") | split("\n") | .[0])))' \
        '(.commands // {}) | to_entries[] | .key + ": " +
            ((.value | if type == "object" then .description // "[script]" else . end) | tostring | split("\n")[0])' |
        sort
}

# Run a command by name, without relying on the command-not-found hook
_gnarly_run_by_name() {
    if [ ! -f "$GNARLY_CFG_FILE" ]; then
        _gerror "No gnarly configuration found"
        return $E_COMMAND_NOT_FOUND
    fi

    if _gnarly_is_running "$1"; then
        _gerror "Command '$1' can't call itself"
        return $E_COMMAND_NOT_FOUND
    fi

    local _gnarly_definition
    _gnarly_definition=$(_gnarly_lookup "$1") || {
        _gerror "Command not found: $1"
        return $E_COMMAND_NOT_FOUND
    }
    _gnarly_start "$_gnarly_definition" "$@"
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
# 2. Command with script and optional description and arguments
#
#    commands:
#      showfs:
#        description: Show the file system that a file is on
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

    # The user made this file, so it needs no approval until it changes
    if _gnarly_find_cfg_file && [ "$GNARLY_CFG_FILE" -ef "$GNARLY_FILENAME" ]; then
        _gnarly_allow > /dev/null
    fi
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
  run <command> [arguments]
                  Run a gnarly command. Use this in scripts, and for a command
                  that has the same name as a program
  allow           Let gnarly run the commands in the current .gnarly.yml file.
                  Needed once for each file, and again when the file changes
  deny            Take that back

If no command or option is provided, gnarly will list all available commands.

Examples:
  gnarly
  gnarly init
  gnarly show mycommand
  gnarly run mycommand argument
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
        run)
            if [ $# -lt 2 ]; then
                _gerror "Usage: gnarly run <command> [arguments]"
                return $E_INVALID_ARGS
            fi
            shift
            # A subshell, as with the hook, so that nothing changes the user's shell
            ( _gnarly_run_by_name "$@" )
            ;;
        allow)
            _gnarly_allow
            ;;
        deny)
            _gnarly_deny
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
            _gerror "Usage: gnarly [init | show <command> | run <command> | allow | deny | --verbose | --version | --help]"
            return $E_INVALID_ARGS
    esac
}

# bash 3.2, which macOS comes with, has no command-not-found hook. There, define
# a function for each command, so that a command can still call other ones.
_gnarly_define_commands() {
    local name
    while IFS= read -r name; do
        if [[ "$name" =~ ^[a-zA-Z0-9_.-]+$ ]] && ! type "$name" >/dev/null 2>&1; then
            eval "$name() { (command_not_found_handle $name \"\$@\"); }"
        fi
    done <<< "$(gnarly)"
}

# When this file is run instead of sourced, act as the "gnarly" command.
# The first two options are for the zsh handler above.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    case "$1" in
        --lookup)
            _gnarly_find_cfg_file && _gnarly_lookup "$2"
            ;;
        --run-definition)
            _gnarly_find_cfg_file
            _gnarly_start "$2" "${@:3}"
            ;;
        *)
            gnarly "$@"
            ;;
    esac
fi
