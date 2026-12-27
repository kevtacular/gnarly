#!/bin/bash

source common.sh

# Tests of gnarly in zsh. They start a new zsh, without the user's own startup
# files, that has gnarly loaded.
in_zsh() {
    GNARLY_PATH=$TEST_DIR zsh -f -c "source '$TEST_ROOT/../gnarly.sh'; $1"
}

create_gnarly_file() {
    cat > .gnarly.yml << 'EOF'
commands:
  g-hello: echo "hello"
  g-greet:
    args: [G_NAME]
    script: |
      echo "Hello, $G_NAME!"
  g-params: printf '[%s]' "$@"
  g-exit: sh -c "exit $1"
  g-shout: tr a-z A-Z
  g-outer: g-params "$1" nested
  g-loop: g-loop
  g-bash: words="a b"; set -- $words; list=(x y); echo "$# ${list[0]} ${BASH_VERSION:+bash}"
  g-dir: echo "$GNARLY_CFG_DIR"
EOF
    gnarly allow > /dev/null
}

test_zsh_commands() {
    create_gnarly_file
    assertEquals "hello" "$(in_zsh g-hello)"
    assertEquals "Hello, Ada Lovelace!" "$(in_zsh 'g-greet "Ada Lovelace"')"
    assertEquals '[a b][$HOME;x][]' "$(in_zsh "g-params 'a b' '\$HOME;x' ''")"
    assertEquals "GECKO" "$(echo gecko | in_zsh g-shout)"
    assertEquals "$TEST_DIR" "$(in_zsh 'mkdir sub; cd sub; g-dir')"
}

test_zsh_runs_scripts_in_bash() {
    create_gnarly_file
    assertEquals "2 x bash" "$(in_zsh g-bash)"
}

test_zsh_command_calls_another() {
    create_gnarly_file
    assertEquals "[a b][nested]" "$(in_zsh 'g-outer "a b"')"
    assertContains "$(in_zsh g-loop 2>&1)" "g-loop"
}

test_zsh_exit_status() {
    create_gnarly_file
    local expected
    for expected in 0 1 2 127; do
        result=$(in_zsh "g-exit $expected" 2>&1)
        assertEquals "Should pass on the exit status" "$expected" $?
        assertEquals "Should not report a failing command as missing" "" "$result"
    done
}

test_zsh_command_not_found() {
    create_gnarly_file
    result=$(in_zsh nonexistent_command 2>&1)
    assertEquals 127 $?
    assertEquals "zsh: command not found: nonexistent_command" "$result"
}

test_zsh_keeps_previous_handler() {
    create_gnarly_file
    result=$(GNARLY_PATH=$TEST_DIR zsh -f -c '
        command_not_found_handler() { echo "try: brew install $1"; return 127 }
        source "$1/gnarly.sh"
        source "$1/gnarly.sh"
        g-hello
        nonexistent_command' _ "$TEST_ROOT/..")
    assertEquals $'hello\ntry: brew install nonexistent_command' "$result"
}

test_zsh_gnarly_command() {
    assertContains "$(in_zsh 'gnarly init')" "Creating .gnarly.yml"
    assertEquals "gecho" "$(in_zsh gnarly)"
    assertEquals 'echo "gecko"' "$(in_zsh 'gnarly show gecho')"
    assertEquals "gecko" "$(in_zsh 'gnarly run gecho')"
    assertContains "$(in_zsh 'gnarly --version')" "version v$(cat "$GNARLY_HOME/VERSION")"
}

test_zsh_needs_approval() {
    create_gnarly_file
    in_zsh 'gnarly deny' > /dev/null
    result=$(in_zsh g-hello 2>&1)
    assertEquals 126 $?
    assertContains "$result" "'g-hello' was not run, because you haven't allowed $TEST_DIR/.gnarly.yml"
    assertEquals "hello" "$(in_zsh 'gnarly allow > /dev/null; g-hello')"
}

test_zsh_command_of_parent_directory() {
    create_gnarly_file
    mkdir sub
    printf 'commands:\n  g-hello: echo sub; g-hello\n' > sub/.gnarly.yml
    cd sub || exit 1
    assertEquals "$TEST_DIR" "$(in_zsh g-dir)"

    result=$(in_zsh g-hello 2>&1)
    assertEquals 126 $?
    assertContains "$result" "run: gnarly allow $TEST_DIR/sub/.gnarly.yml"

    in_zsh 'gnarly allow' > /dev/null
    assertEquals $'sub\nhello' "$(in_zsh g-hello)"
}

# Settings that are not exported in .zshrc still apply
test_zsh_settings() {
    printf 'commands:\n  g-other: echo other\n' > other.yml
    result=$(cd "$TEST_DIR" && unset GNARLY_PATH && zsh -f -c '
        GNARLY_PATH=$PWD; GNARLY_FILENAME=other.yml
        source "$1/gnarly.sh"
        gnarly allow > /dev/null
        g-other' _ "$TEST_ROOT/..")
    assertEquals "other" "$result"
}

test_zsh_leaves_path_alone() {
    create_gnarly_file
    assertEquals "same" "$(in_zsh 'before=$PATH; gnarly >/dev/null; [[ $PATH == $before ]] && echo same')"
}

if ! command -v zsh >/dev/null 2>&1; then
    echo "Skipped, because zsh is not installed"
    exit 0
fi

# Load and run the tests
source "$SHUNIT_HOME/shunit2"
