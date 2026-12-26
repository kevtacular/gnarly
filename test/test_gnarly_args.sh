#!/bin/bash

source common.sh

create_gnarly_args_file() {
    cat > .gnarly.yml << EOF
commands:
  greet:
    args:
      - G_NAME
    script: |
      echo "Hello, \$G_NAME!"
EOF
    gnarly allow > /dev/null
}

create_gnarly_invalid_args_file() {
    cat > .gnarly.yml << EOF
commands:
  greet_invalid:
    args:
      - G_NAME-invalid
    script: |
      echo "Hello, \$G_NAME-invalid!"
EOF
    gnarly allow > /dev/null
}

test_command_with_args() {
    create_gnarly_args_file
    result=$(greet "World")
    assertEquals "Should handle command arguments" "Hello, World!" "$result"
}

test_missing_args() {
    create_gnarly_args_file
    result=$(greet 2>&1)
    assertContains "Should error on missing arguments" "$result" "Missing required argument"
}

test_invalid_arg_name() {
    create_gnarly_invalid_args_file
    result=$(greet_invalid "World" 2>&1)
    assertContains "Should error on invalid argument name" "$result" "Invalid argument name"
}

test_args_are_literal() {
    create_gnarly_args_file
    assertEquals "Hello, Ada Lovelace!" "$(greet "Ada Lovelace")"
    assertEquals 'Hello, $HOME; `id` "x"!' "$(greet '$HOME; `id` "x"')"
    assertEquals "Hello, *!" "$(greet '*')"
    assertEquals "Hello, !" "$(greet '')"
}

test_any_valid_arg_name() {
    # These were once the names of gnarly's own variables
    cat > .gnarly.yml << 'EOF'
commands:
  g-names:
    args: [cmd, arg, i, status, dir]
    script: echo "$cmd $arg $i $status $dir"
EOF
    gnarly allow > /dev/null
    assertEquals "1 2 3 4 5" "$(g-names 1 2 3 4 5)"
}

test_positional_parameters() {
    cat > .gnarly.yml << 'EOF'
commands:
  g-simple: printf '[%s]' "$@"
  g-named:
    args: [G_FIRST]
    script: echo "$G_FIRST $1 $2 $#"
EOF
    gnarly allow > /dev/null
    assertEquals "[a b][c]" "$(g-simple "a b" c)"
    assertEquals "x x y 2" "$(g-named x y)"
}

# Load and run the tests
source "$SHUNIT_HOME/shunit2"
