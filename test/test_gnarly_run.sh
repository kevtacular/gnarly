#!/bin/bash

source common.sh

# Tests of "gnarly run", which must work without the command-not-found hook, so
# this suite also runs with bash 3.2

create_gnarly_file() {
    cat > .gnarly.yml << 'EOF'
commands:
  test: printf '[%s]' "$@"
  g-greet:
    description: |
      Say hello to someone
      in a friendly way
    args: [G_NAME]
    script: echo "Hello, $G_NAME!"
  g-exit: sh -c "exit $1"
  g-outer: g-greet "$1" && gnarly run test nested
  g-loop: gnarly run g-loop
  g-script: |
    G_LEFT_BEHIND=yes
    cd /
EOF
    gnarly allow > /dev/null
}

test_run() {
    create_gnarly_file
    assertEquals "Hello, Ada Lovelace!" "$(gnarly run g-greet "Ada Lovelace")"
    assertContains "$(gnarly run g-greet 2>&1)" "Missing required argument"
}

test_run_command_named_like_a_builtin() {
    create_gnarly_file
    assertEquals "[a b][c]" "$(gnarly run test "a b" c)"
}

test_run_exit_status() {
    create_gnarly_file
    local expected
    for expected in 0 2 127; do
        result=$(gnarly run g-exit "$expected" 2>&1)
        assertEquals "$expected" $?
        assertEquals "" "$result"
    done
}

test_run_unknown_command() {
    result=$(gnarly run g-nothing 2>&1)
    assertEquals 127 $?
    assertContains "$result" "No gnarly configuration found"

    create_gnarly_file
    result=$(gnarly run g-nothing 2>&1)
    assertEquals 127 $?
    assertContains "$result" "Command not found: g-nothing"

    result=$(gnarly run 2>&1)
    assertEquals 1 $?
    assertContains "$result" "Usage: gnarly run"
}

test_run_calls_other_commands() {
    create_gnarly_file
    assertEquals $'Hello, Ada!\n[nested]' "$(gnarly run g-outer Ada)"
    assertContains "$(gnarly run g-loop 2>&1)" "can't call itself"
}

test_run_leaves_shell_alone() {
    create_gnarly_file
    G_LEFT_BEHIND=no
    gnarly run g-script
    assertEquals "no" "$G_LEFT_BEHIND"
    assertEquals "$TEST_DIR" "$PWD"
}

test_run_without_sourcing() {
    create_gnarly_file
    result=$(GNARLY_PATH=$TEST_DIR bash "$TEST_ROOT/../gnarly.sh" run g-outer Ada)
    assertEquals $'Hello, Ada!\n[nested]' "$result"
}

test_descriptions() {
    create_gnarly_file
    result=$(gnarly --verbose)
    assertContains "$result" "g-greet: Say hello to someone"
    assertNotContains "$result" "friendly"
    assertContains "$result" "g-exit: sh -c"
}

# Load and run the tests
source "$SHUNIT_HOME/shunit2"
