#!/bin/bash

source common.sh

# Command execution tests
test_simple_command() {
    gnarly init > /dev/null
    result=$(gecho)
    assertEquals "Should execute simple command" "gecko" "$result"
}

test_script_command() {
    cat > .gnarly.yml << EOF
commands:
  testscript:
    script: |
      echo "Line 1"
      echo "Line 2"
EOF
    gnarly allow > /dev/null
    expected=$'Line 1\nLine 2'
    result=$(testscript)
    assertEquals "Should execute multi-line script" "$expected" "$result"
}

test_command_not_found() {
    result=$(nonexistent_command 2>&1)
    assertContains "Should handle nonexistent commands" "$result" "command not found"
}

test_command_not_found_status() {
    nonexistent_command 2> /dev/null
    assertEquals "Should return 127 with no config file" 127 $?

    gnarly init > /dev/null
    nonexistent_command 2> /dev/null
    assertEquals "Should return 127 with a config file" 127 $?
    assertEquals "Should print the message on stderr" "" "$(nonexistent_command 2> /dev/null)"
}

test_exit_status_of_script() {
    cat > .gnarly.yml << 'EOF'
commands:
  g-exit: sh -c "exit $1"
EOF
    gnarly allow > /dev/null
    local expected
    for expected in 0 1 2 3 127; do
        result=$(g-exit "$expected" 2>&1)
        assertEquals "Should pass on the exit status" "$expected" $?
        assertEquals "Should not report a failing command as missing" "" "$result"
    done
}

test_stdin() {
    cat > .gnarly.yml << 'EOF'
commands:
  g-shout: tr a-z A-Z
EOF
    gnarly allow > /dev/null
    assertEquals "GECKO" "$(echo gecko | g-shout)"
}

test_command_calls_another() {
    cat > .gnarly.yml << 'EOF'
commands:
  g-outer: g-inner "$1"
  g-inner: echo "inner $1"
EOF
    gnarly allow > /dev/null
    assertEquals "inner x" "$(g-outer x)"
}

test_command_calls_same_name_in_subdirectory() {
    mkdir sub
    printf 'commands:\n  g-build: echo root; cd sub && g-build\n' > .gnarly.yml
    printf 'commands:\n  g-build: echo sub\n' > sub/.gnarly.yml
    gnarly allow > /dev/null
    (cd sub && gnarly allow > /dev/null)
    assertEquals $'root\nsub' "$(g-build)"
}

test_command_calls_itself() {
    cat > .gnarly.yml << 'EOF'
commands:
  g-loop: g-loop
  g-ping: g-pong
  g-pong: g-ping
EOF
    gnarly allow > /dev/null
    (g-loop > /dev/null 2>&1)
    assertEquals 127 $?
    (g-ping > /dev/null 2>&1)
    assertEquals 127 $?
}

test_keeps_previous_handler() {
    gnarly init > /dev/null
    result=$(bash -c '
        command_not_found_handle() { echo "try: apt install $1"; return 127; }
        GNARLY_PATH=$PWD
        source "$1/gnarly.sh"
        source "$1/gnarly.sh"
        gecho
        nonexistent_command
        echo $?' _ "$GNARLY_HOME")
    assertEquals $'gecko\ntry: apt install nonexistent_command\n127' "$result"
}

test_missing_yq() {
    mkdir bin
    ln -s "$(command -v dirname)" bin/dirname
    result=$(PATH=$PWD/bin; nonexistent_command 2>&1)
    assertNotContains "Should not need yq without a config file" "$result" "yq"

    gnarly init > /dev/null
    result=$(PATH=$PWD/bin; gecho 2>&1)
    assertContains "$result" "yq is required"
    result=$(PATH=$PWD/bin; gnarly 2>&1)
    assertContains "$result" "yq is required"
}

test_needs_approval() {
    printf 'commands:\n  g-touch: touch ran\n' > .gnarly.yml
    result=$(g-touch 2>&1)
    assertEquals 126 $?
    assertFalse "Should not run the command" "[ -e ran ]"
    assertContains "$result" "run: gnarly allow"
    assertNotContains "A name that isn't in the file is just not found" "$(nonexistent_command 2>&1)" "allow"

    gnarly allow > /dev/null
    g-touch
    assertTrue "[ -e ran ]"
}

test_command_of_parent_directory() {
    mkdir sub
    printf 'commands:\n  g-parent: echo parent\n  g-both: echo parent "$@"\n' > .gnarly.yml
    printf 'commands:\n  g-both: echo sub; g-both x\n' > sub/.gnarly.yml
    cd sub || exit 1
    gnarly allow .. > /dev/null
    assertEquals "parent" "$(g-parent)"

    result=$(g-both 2>&1)
    assertEquals 126 $?
    assertContains "$result" "you haven't allowed $PWD/.gnarly.yml"

    gnarly allow > /dev/null
    assertEquals $'sub\nparent x' "$(g-both)"
}

# Load and run the tests
source "$SHUNIT_HOME/shunit2"