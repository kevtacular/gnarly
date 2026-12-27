#!/bin/bash

source common.sh

# Tests of config files in several parent directories. They use "gnarly run", so
# that this suite also runs with bash 3.2.

# top/.gnarly.yml, top/project/.gnarly.yml and top/project/src, without a file.
# The tests run in top/project/src.
create_gnarly_files() {
    mkdir -p top/project/src
    cat > top/.gnarly.yml << 'EOF'
commands:
  g-top: echo "top in ${PWD##*/}"
  g-both: echo "top $GNARLY_CFG_DIR"
  g-extended: echo "top $*"
  g-calls: gnarly run g-both
EOF
    cat > top/project/.gnarly.yml << 'EOF'
commands:
  g-project: gnarly run g-top
  g-both:
    description: The project's own
    script: echo "project $GNARLY_CFG_DIR"
  g-extended: echo "project"; gnarly run g-extended "$@" more
EOF
    cd top/project/src || exit 1
    TOP=$TEST_DIR/top
}

allow_all() {
    gnarly allow > /dev/null
    gnarly allow "$TOP" > /dev/null
}

test_commands_of_all_files() {
    create_gnarly_files
    allow_all
    assertEquals "Should run a parent's command where the user is" "top in src" "$(gnarly run g-top)"
    assertEquals "Should call a parent's command" "top in src" "$(gnarly run g-project)"
}

test_nearest_file_wins() {
    create_gnarly_files
    allow_all
    assertEquals "project $TOP/project" "$(gnarly run g-both)"
    assertEquals "Also for a parent's command" "project $TOP/project" "$(gnarly run g-calls)"
    cd ../..
    assertEquals "top $TOP" "$(gnarly run g-both)"
}

test_command_extends_the_one_it_overrides() {
    create_gnarly_files
    allow_all
    assertEquals $'project\ntop a b more' "$(gnarly run g-extended "a b")"

    # With no other file left to look in, it can't call itself
    echo "commands: {}" > "$TOP/.gnarly.yml"
    gnarly allow "$TOP" > /dev/null
    assertContains "$(gnarly run g-extended 2>&1)" "Command 'g-extended' can't call itself"
}

test_each_file_needs_approval() {
    create_gnarly_files
    result=$(gnarly run g-top 2>&1)
    assertEquals 126 $?
    assertContains "$result" "run: gnarly allow $TOP/.gnarly.yml"

    # Allowing the nearest file doesn't allow its parent
    assertEquals "Allowed $TOP/project/.gnarly.yml" "$(gnarly allow)"
    gnarly run g-top 2> /dev/null
    assertEquals 126 $?

    # The message has the command that allows the right file
    eval "$(echo "$result" | sed -n 's/.*If you trust it, run: //p')" > /dev/null
    assertEquals "top in src" "$(gnarly run g-top)"
}

test_parent_works_before_project_is_allowed() {
    create_gnarly_files
    gnarly allow "$TOP" > /dev/null
    assertEquals "top in src" "$(gnarly run g-top)"
}

test_no_silent_swap() {
    create_gnarly_files
    gnarly allow "$TOP" > /dev/null
    result=$(gnarly run g-both 2>&1)
    assertEquals 126 $?
    assertContains "$result" "you haven't allowed $TOP/project/.gnarly.yml"
    assertNotContains "$result" "top $TOP"

    gnarly allow > /dev/null
    echo "# changed" >> ../.gnarly.yml
    result=$(gnarly run g-both 2>&1)
    assertEquals 126 $?
    assertContains "$result" "has changed since you allowed it"
    assertContains "$result" "run: gnarly allow $TOP/project/.gnarly.yml"

    # A file that can't be read may override the command too
    echo "invalid: yaml: content" > ../.gnarly.yml
    result=$(gnarly run g-top 2>&1)
    assertEquals 127 $?
    assertContains "$result" "yq could not read $TOP/project/.gnarly.yml"
}

test_allow_and_deny_a_named_file() {
    create_gnarly_files
    assertEquals "Allowed $TOP/.gnarly.yml" "$(gnarly allow ../../.gnarly.yml)"
    assertEquals "No longer allowed: $TOP/.gnarly.yml" "$(gnarly deny "$TOP/")"
    gnarly run g-top 2> /dev/null
    assertEquals 126 $?
    assertEquals "Allowed $TOP/project/.gnarly.yml" "$(cd .. && gnarly allow .gnarly.yml)"
}

test_allow_a_file_that_gnarly_does_not_use() {
    create_gnarly_files
    result=$(gnarly allow missing 2>&1)
    assertEquals 2 $?
    assertContains "$result" "File not found: missing"

    touch other.yml
    result=$(gnarly allow other.yml 2>&1)
    assertEquals 1 $?
    assertContains "$result" "gnarly doesn't use other.yml"

    result=$(GNARLY_PATH=$TOP/project; gnarly allow "$TOP/.gnarly.yml" 2>&1)
    assertEquals 1 $?
    assertContains "$result" "gnarly doesn't use $TOP/.gnarly.yml"
}

test_gnarly_path_limits_the_parents() {
    create_gnarly_files
    allow_all
    export GNARLY_PATH=$TOP/project
    result=$(gnarly run g-top 2>&1)
    assertEquals 127 $?
    assertEquals $'g-project\ng-both\ng-extended' "$(gnarly)"
    GNARLY_PATH=$TEST_DIR
}

test_lists() {
    create_gnarly_files
    assertEquals $'g-project\ng-both\ng-extended\ng-top\ng-calls' "$(gnarly)"

    expected="# $TOP/project/.gnarly.yml
g-both: The project's own
g-extended: echo \"project\"; gnarly run g-extended \"\$@\" more
g-project: gnarly run g-top
# $TOP/.gnarly.yml
g-calls: gnarly run g-both
g-top: echo \"top in \${PWD##*/}\""
    assertEquals "$expected" "$(gnarly --verbose)"
}

test_list_with_an_unreadable_file() {
    create_gnarly_files
    echo "invalid: yaml: content" > ../.gnarly.yml
    result=$(gnarly 2> /dev/null)
    assertNotEquals 0 $?
    assertContains "$result" "g-top"
}

test_show() {
    create_gnarly_files
    assertEquals "gnarly run g-both" "$(gnarly show g-calls)"
    assertContains "$(gnarly show g-both)" "The project's own"
}

# Load and run the tests
source "$SHUNIT_HOME/shunit2"
