#!/bin/bash

source common.sh

# These tests cover what differs between the two tools named yq
# (mikefarah/yq and kislyuk/yq). CI runs every suite with both.

create_gnarly_file() {
    cat > .gnarly.yml << 'EOF'
commands:
  zebra: echo "a \"quoted\" word"
  my-command: echo hyphen
  my.command: echo dot
  two-lines: |
    echo one
    echo two
  greet:
    args:
      - G_GREETING
      - G_NAME
    script: |
      echo "$G_GREETING, $G_NAME!"
  short-form: {args: [G_NAME], script: 'echo "Hi, $G_NAME"'}
  g-empty:
EOF
    gnarly allow > /dev/null
}

test_quotes_are_kept() {
    create_gnarly_file
    assertEquals 'a "quoted" word' "$(zebra)"
}

test_names_with_punctuation() {
    create_gnarly_file
    assertEquals "hyphen" "$(my-command)"
    assertEquals "dot" "$(my.command)"
}

test_multi_line_simple_command() {
    create_gnarly_file
    assertEquals $'one\ntwo' "$(two-lines)"
}

test_args() {
    create_gnarly_file
    assertEquals "Hello, World!" "$(greet Hello World)"
    assertEquals "Hi, World" "$(short-form World)"
}

test_empty_command_is_not_found() {
    create_gnarly_file
    assertContains "$(g-empty 2>&1)" "command not found"
}

test_name_with_quote_is_not_found() {
    create_gnarly_file
    local name='zebra"'
    assertContains "$("$name" 2>&1)" "command not found"
}

test_list_keeps_file_order() {
    create_gnarly_file
    assertEquals $'zebra\nmy-command\nmy.command\ntwo-lines\ngreet\nshort-form\ng-empty' "$(gnarly)"
}

test_show_name_with_punctuation() {
    create_gnarly_file
    assertEquals "echo hyphen" "$(gnarly show my-command)"
    assertEquals $'args:\n  - G_GREETING\n  - G_NAME\nscript: |\n  echo "$G_GREETING, $G_NAME!"' "$(gnarly show greet)"
}

test_unsupported_yq_version() {
    create_gnarly_file
    yq() { echo "yq version 3.4.1"; }
    result=$(gnarly 2>&1)
    unset -f yq
    assertContains "$result" "gnarly needs version 4 of yq"
}

# Load and run the tests
source "$SHUNIT_HOME/shunit2"
