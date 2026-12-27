#!/bin/bash

source common.sh

# Tests of the approval that a config file needs. They use "gnarly run", so that
# this suite also runs with bash 3.2.

create_gnarly_file() {
    cat > .gnarly.yml << 'EOF'
commands:
  g-touch: touch ran
  g-args:
    args: [G_NAME]
    script: touch ran
EOF
}

assert_not_run() {
    assertEquals "Should return 126" 126 "$1"
    assertFalse "Should not run the command" "[ -e ran ]"
}

test_new_file_needs_approval() {
    create_gnarly_file
    result=$(gnarly run g-touch 2>&1)
    assert_not_run $?
    assertContains "$result" "'g-touch' was not run, because you haven't allowed $PWD/.gnarly.yml"
    assertContains "$result" "gnarly allow"

    result=$(gnarly run g-args x 2>&1)
    assert_not_run $?

    assertEquals "Allowed $PWD/.gnarly.yml" "$(gnarly allow)"
    result=$(gnarly run g-touch 2>&1)
    assertEquals 0 $?
    assertEquals "" "$result"
    assertTrue "[ -e ran ]"
}

test_changed_file_needs_approval() {
    create_gnarly_file
    gnarly allow > /dev/null
    echo "  g-new: echo new" >> .gnarly.yml
    result=$(gnarly run g-touch 2>&1)
    assert_not_run $?
    assertContains "$result" "has changed since you allowed it"

    # The message has a command that shows the change
    diff_command=$(echo "$result" | sed -n 's/.*To see the changes, run: //p')
    assertContains "$(eval "$diff_command")" "> "

    gnarly allow > /dev/null
    assertEquals "new" "$(gnarly run g-new)"
}

test_undoing_a_change_needs_no_approval() {
    create_gnarly_file
    gnarly allow > /dev/null
    cp .gnarly.yml original
    echo "  g-new: echo new" >> .gnarly.yml
    cp original .gnarly.yml
    gnarly run g-touch
    assertTrue "[ -e ran ]"
}

test_deny() {
    create_gnarly_file
    gnarly allow > /dev/null
    assertEquals "No longer allowed: $PWD/.gnarly.yml" "$(gnarly deny)"
    gnarly run g-touch 2> /dev/null
    assert_not_run $?
}

test_approval_is_for_one_file() {
    create_gnarly_file
    gnarly allow > /dev/null
    mkdir "other project"
    cp .gnarly.yml "other project"
    cd "other project" || exit 1
    result=$(gnarly run g-touch 2>&1)
    assert_not_run $?

    gnarly allow > /dev/null
    gnarly run g-touch
    assertTrue "[ -e ran ]"
}

test_reading_needs_no_approval() {
    create_gnarly_file
    assertEquals $'g-touch\ng-args' "$(gnarly 2>&1)"
    assertContains "$(gnarly --verbose 2>&1)" "g-touch: touch ran"
    assertEquals "touch ran" "$(gnarly show g-touch 2>&1)"
}

test_init_allows_the_new_file() {
    gnarly init > /dev/null
    assertEquals "gecko" "$(gnarly run gecho)"
    echo "  g-new: echo new" >> .gnarly.yml
    assertContains "$(gnarly run g-new 2>&1)" "has changed"
}

test_without_a_file() {
    result=$(gnarly allow 2>&1)
    assertEquals 2 $?
    assertContains "$result" "No gnarly configuration found"
    result=$(gnarly deny 2>&1)
    assertEquals 2 $?
}

test_command_that_calls_another_file() {
    mkdir sub
    printf 'commands:\n  g-outer: cd sub && gnarly run g-inner\n' > .gnarly.yml
    printf 'commands:\n  g-inner: touch ran\n' > sub/.gnarly.yml
    gnarly allow > /dev/null
    gnarly run g-outer 2> /dev/null
    assertEquals 126 $?
    assertFalse "[ -e sub/ran ]"
}

# Load and run the tests
source "$SHUNIT_HOME/shunit2"
