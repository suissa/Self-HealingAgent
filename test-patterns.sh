#!/bin/bash

################################################################################
# Pattern Tester - Validate error patterns without running full application
#
# Usage:
#   ./test-patterns.sh              # Run all tests
#   ./test-patterns.sh postgres     # Run PostgreSQL tests only
#   ./test-patterns.sh --verbose    # Show detailed output
################################################################################

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/error-patterns.conf"
VERBOSE=0
FILTER="${1:-all}"

# Colors
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

################################################################################
# Test Framework
################################################################################

TESTS_PASSED=0
TESTS_FAILED=0
TESTS_TOTAL=0

test_pattern() {
    local test_name="$1"
    local pattern="$2"
    local test_input="$3"
    local should_match="${4:-1}"

    ((TESTS_TOTAL++))

    if [[ "$VERBOSE" == "1" ]]; then
        echo -e "${BLUE}Test:${NC} $test_name"
        echo "  Pattern: $pattern"
        echo "  Input: $test_input"
        echo "  Should match: $should_match"
    fi

    if echo "$test_input" | grep -qE "$pattern"; then
        result=1
    else
        result=0
    fi

    if [[ $result -eq $should_match ]]; then
        echo -e "${GREEN}✓${NC} $test_name"
        ((TESTS_PASSED++))
        return 0
    else
        echo -e "${RED}✗${NC} $test_name"
        if [[ "$VERBOSE" == "1" ]]; then
            echo "  Expected match: $should_match, got: $result"
        fi
        ((TESTS_FAILED++))
        return 1
    fi
}

################################################################################
# PostgreSQL Tests
################################################################################

test_postgres() {
    echo -e "\n${BLUE}=== PostgreSQL Tests ===${NC}"

    test_pattern \
        "postgres_startup_delay" \
        "failed to connect to.*postgres.*FATAL: the database system is starting up" \
        'failed to connect to `host=localhost user=postgres database=postgres`: server error (FATAL: the database system is starting up (SQLSTATE 57P03))' \
        1

    test_pattern \
        "postgres_connection_refused" \
        "failed to connect to.*postgres.*connection refused" \
        'failed to connect to `host=localhost user=postgres database=postgres`: server error (FATAL: connection refused (SQLSTATE 08001))' \
        1

    test_pattern \
        "postgres_no_such_host" \
        "failed to connect to.*postgres.*no such host or network path" \
        'failed to connect to `host=invalid.host user=postgres database=postgres`: server error (FATAL: no such host or network path (SQLSTATE 08001))' \
        1

    test_pattern \
        "postgres_false_positive_avoided" \
        "failed to connect to.*postgres.*FATAL: the database system is starting up" \
        'Successfully connected to postgres' \
        0
}

################################################################################
# Docker Tests
################################################################################

test_docker() {
    echo -e "\n${BLUE}=== Docker Tests ===${NC}"

    test_pattern \
        "docker_not_running" \
        "docker: command not found" \
        'docker: command not found' \
        1

    test_pattern \
        "docker_socket_error" \
        "Cannot connect to the Docker daemon" \
        'Cannot connect to the Docker daemon at unix:///var/run/docker.sock. Is the docker daemon running?' \
        1
}

################################################################################
# Redis Tests
################################################################################

test_redis() {
    echo -e "\n${BLUE}=== Redis Tests ===${NC}"

    test_pattern \
        "redis_connection_refused" \
        "Error.*Redis.*connection refused" \
        'Error: Redis at localhost:6379 connection refused' \
        1

    test_pattern \
        "redis_cannot_connect" \
        "Cannot connect to Redis" \
        'FATAL: Cannot connect to Redis at localhost:6379' \
        1
}

################################################################################
# Network Tests
################################################################################

test_network() {
    echo -e "\n${BLUE}=== Network Tests ===${NC}"

    test_pattern \
        "service_not_reachable" \
        "Cannot reach service" \
        'Cannot reach service at http://localhost:3000' \
        1

    test_pattern \
        "port_already_in_use" \
        "Address already in use" \
        'Error: Address already in use :::3000' \
        1
}

################################################################################
# File System Tests
################################################################################

test_filesystem() {
    echo -e "\n${BLUE}=== File System Tests ===${NC}"

    test_pattern \
        "permission_denied" \
        "Permission denied" \
        'Error: Permission denied (os error 13)' \
        1

    test_pattern \
        "file_not_found" \
        "No such file or directory" \
        'Error: No such file or directory (os error 2)' \
        1
}

################################################################################
# Config Tests
################################################################################

test_config() {
    echo -e "\n${BLUE}=== Configuration Tests ===${NC}"

    test_pattern \
        "invalid_config" \
        "Invalid configuration" \
        'FATAL: Invalid configuration at line 42' \
        1

    test_pattern \
        "missing_env_var" \
        "environment variable" \
        'Error: Missing required environment variable DATABASE_URL' \
        1
}

################################################################################
# Language CLI Tests
################################################################################

test_language_cli() {
    echo -e "\n${BLUE}=== Language CLI Tests ===${NC}"

    test_pattern \
        "zig_no_build_file" \
        "no build.zig file found" \
        'error: no build.zig file found, in the current directory or any parent directories' \
        1

    test_pattern \
        "zig_init_suggestion" \
        "initialize build.zig template file with" \
        "info: initialize build.zig template file with 'zig init'" \
        1

    test_pattern \
        "go_missing_mod" \
        "go.mod file not found" \
        'go: go.mod file not found in current directory or any parent directory' \
        1

    test_pattern \
        "cargo_missing_toml" \
        "could not find \`Cargo.toml\`" \
        'error: could not find `Cargo.toml` in `/app` or any parent directory' \
        1

    test_pattern \
        "npm_missing_package_json" \
        "enoent ENOENT: no such file or directory, open 'package.json'" \
        "npm ERR! enoent ENOENT: no such file or directory, open 'package.json'" \
        1

    test_pattern \
        "composer_missing_json" \
        "Composer could not find a composer.json" \
        'Composer could not find a composer.json file in /app. Use composer init to create one' \
        1
}

################################################################################
# Pattern File Validation
################################################################################

validate_patterns_file() {
    echo -e "\n${BLUE}=== Pattern File Validation ===${NC}"

    if [[ ! -f "$CONFIG_FILE" ]]; then
        echo -e "${RED}✗${NC} Configuration file not found: $CONFIG_FILE"
        return 1
    fi

    echo -e "${GREEN}✓${NC} Configuration file found"

    local pattern_count=0
    local invalid_count=0

    while IFS='|' read -r name pattern category pipeline; do
        # Skip comments and empty lines
        [[ "$name" =~ ^#.*$ ]] && continue
        [[ -z "$name" ]] && continue

        ((pattern_count++))

        # Validate regex syntax (grep status 2 indicates invalid regex)
        echo "" | grep -E "$pattern" 2>/dev/null >/dev/null
        local grep_status=$?
        if [[ $grep_status -eq 2 ]]; then
            echo -e "${RED}✗${NC} Invalid regex in pattern: $name"
            echo "  Pattern: $pattern"
            ((invalid_count++))
        fi

        # Check for empty fields
        if [[ -z "$category" ]] || [[ -z "$pipeline" ]]; then
            echo -e "${RED}✗${NC} Missing fields in pattern: $name"
            ((invalid_count++))
        fi
    done < <(cat "$CONFIG_FILE")

    echo -e "${GREEN}✓${NC} Found $pattern_count patterns"

    if [[ $invalid_count -gt 0 ]]; then
        echo -e "${RED}✗${NC} Found $invalid_count invalid patterns"
        return 1
    else
        echo -e "${GREEN}✓${NC} All patterns are valid"
        return 0
    fi
}

################################################################################
# Results Summary
################################################################################

print_summary() {
    echo -e "\n${BLUE}=== Test Summary ===${NC}"
    echo "Total tests: $TESTS_TOTAL"
    echo -e "Passed: ${GREEN}$TESTS_PASSED${NC}"
    echo -e "Failed: ${RED}$TESTS_FAILED${NC}"

    if [[ $TESTS_FAILED -eq 0 ]]; then
        echo -e "\n${GREEN}All tests passed!${NC}"
        return 0
    else
        echo -e "\n${RED}Some tests failed!${NC}"
        return 1
    fi
}

################################################################################
# Main
################################################################################

main() {
    # Check for verbose flag
    if [[ "$FILTER" == "--verbose" ]]; then
        VERBOSE=1
        FILTER="all"
    fi

    echo -e "${BLUE}Healme - Pattern Tester${NC}"
    echo "Testing error patterns from: $CONFIG_FILE"
    echo ""

    # Validate pattern file first
    if ! validate_patterns_file; then
        return 1
    fi

    # Run tests based on filter
    case "$FILTER" in
        "all" | "postgres")
            test_postgres
            ;&
        "all" | "docker")
            test_docker
            ;&
        "all" | "redis")
            test_redis
            ;&
        "all" | "network")
            test_network
            ;&
        "all" | "filesystem")
            test_filesystem
            ;&
        "all" | "config")
            test_config
            ;&
        "all" | "language")
            test_language_cli
            ;;
        *)
            echo "Unknown filter: $FILTER"
            echo "Available filters: postgres, docker, redis, network, filesystem, config, language, all"
            return 1
            ;;
    esac

    print_summary
}

main "$@"
