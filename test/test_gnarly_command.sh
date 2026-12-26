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
    assertEquals "GECKO" "$(echo gecko | g-shout)"
}

test_command_calls_another() {
    cat > .gnarly.yml << 'EOF'
commands:
  g-outer: g-inner "$1"
  g-inner: echo "inner $1"
EOF
    assertEquals "inner x" "$(g-outer x)"
}

test_command_calls_same_name_in_subdirectory() {
    mkdir sub
    printf 'commands:\n  g-build: echo root; cd sub && g-build\n' > .gnarly.yml
    printf 'commands:\n  g-build: echo sub\n' > sub/.gnarly.yml
    assertEquals $'root\nsub' "$(g-build)"
}

test_command_calls_itself() {
    cat > .gnarly.yml << 'EOF'
commands:
  g-loop: g-loop
  g-ping: g-pong
  g-pong: g-ping
EOF
    assertContains "$(g-loop 2>&1)" "g-loop: command not found"
    assertContains "$(g-ping 2>&1)" "g-ping: command not found"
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

# Load and run the tests
source "$SHUNIT_HOME/shunit2"