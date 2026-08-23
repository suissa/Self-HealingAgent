#!/bin/bash

################################################################################
# Healme - CLI Agent for Auto-Healing Project Startup Errors
#
# Monitors terminal output, detects errors semantically, and executes solutions
# automatically using configurable error patterns and remediation pipelines.
#
# Usage:
#   ./healme.sh make dev
#   ./healme.sh npm run dev
#   ./healme.sh python manage.py runserver
################################################################################

set -o pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/error-patterns.conf"
REMEDIATION_FILE="${SCRIPT_DIR}/remediation-solutions.sh"
LOG_DIR="${SCRIPT_DIR}/.supervisor-logs"
LOG_FILE="${LOG_DIR}/supervisor-$(date +%s).log"
FIFO_PATH="/tmp/supervisor-$$-fifo"
TEMP_OUTPUT="/tmp/supervisor-$$-output.log"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
GRAY='\033[0;37m'
NC='\033[0m' # No Color

# Global state
DETECTED_ERROR=""
DETECTED_PATTERN=""
REMEDIATION_STAGE=0
MAX_REMEDIATION_STAGES=5
REMEDIATION_SUCCESSFUL=0

################################################################################
# Logging & Output
################################################################################

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $*" | tee -a "$LOG_FILE"
}

log_success() {
    echo -e "${GREEN}[✓]${NC} $*" | tee -a "$LOG_FILE"
}

log_error() {
    echo -e "${RED}[✗]${NC} $*" | tee -a "$LOG_FILE"
}

log_warning() {
    echo -e "${YELLOW}[!]${NC} $*" | tee -a "$LOG_FILE"
}

################################################################################
# Setup & Teardown
################################################################################

setup() {
    mkdir -p "$LOG_DIR"
    mkfifo "$FIFO_PATH" 2>/dev/null || true
    log_info "Healme initialized"
    log_info "Logs: $LOG_FILE"
}

cleanup() {
    rm -f "$FIFO_PATH" "$TEMP_OUTPUT" "/tmp/supervisor-$$-success" 2>/dev/null
    log_info "Cleanup completed"
}

trap cleanup EXIT INT TERM

################################################################################
# Error Detection & Categorization
################################################################################

load_error_patterns() {
    if [[ ! -f "$CONFIG_FILE" ]]; then
        log_error "Error patterns config not found: $CONFIG_FILE"
        return 1
    fi
    log_info "Loaded error patterns from $CONFIG_FILE"
}

detect_error() {
    local output="$1"

    # Load patterns from config
    while IFS='|' read -r pattern_name pattern_regex category remediation_pipeline; do
        # Skip comments and empty lines
        [[ "$pattern_name" =~ ^#.*$ ]] && continue
        [[ -z "$pattern_name" ]] && continue

        if echo "$output" | grep -qE "$pattern_regex"; then
            DETECTED_ERROR="$pattern_name"
            DETECTED_PATTERN="$pattern_regex"
            REMEDIATION_STAGE=0

            log_warning "Error detected: $pattern_name (Category: $category)"

            # Extract relevant context from error
            local error_context=$(echo "$output" | grep -oE "$pattern_regex" | head -1)
            log_info "Pattern match: $error_context"

            # Execute remediation pipeline
            execute_remediation_pipeline "$pattern_name" "$remediation_pipeline" "$output"

            return 0
        fi
    done < <(grep -v '^#' "$CONFIG_FILE" | grep -v '^[[:space:]]*$')

    return 1
}

extract_error_context() {
    local output="$1"

    # Extract connection string if present
    if echo "$output" | grep -qo '`[^`]*`'; then
        echo "$output" | grep -oE '`[^`]*`' | sed 's/`//g'
    fi
}

################################################################################
# Remediation Pipeline Execution
################################################################################

execute_remediation_pipeline() {
    local error_name="$1"
    local pipeline="$2"
    local output="$3"

    log_info "Starting remediation pipeline: $pipeline"

    # Parse and execute each step in the pipeline
    IFS=',' read -ra STEPS <<< "$pipeline"

    for step in "${STEPS[@]}"; do
        step=$(echo "$step" | xargs)  # Trim whitespace

        ((REMEDIATION_STAGE++))

        if [[ $REMEDIATION_STAGE -gt $MAX_REMEDIATION_STAGES ]]; then
            log_error "Max remediation stages reached ($MAX_REMEDIATION_STAGES)"
            return 1
        fi

        log_info "Remediation Stage $REMEDIATION_STAGE: $step"

        if execute_solution "$step" "$error_name"; then
            log_success "Stage $REMEDIATION_STAGE succeeded"
        else
            log_warning "Stage $REMEDIATION_STAGE failed, attempting next step"
        fi
    done
}

execute_solution() {
    local solution_name="$1"
    local error_context="$2"

    case "$solution_name" in
        "auto_language_command_remediation")
            auto_language_command_remediation
            ;;
        "start_docker_desktop")
            start_docker_desktop
            ;;
        "start_docker_daemon")
            start_docker_daemon
            ;;
        "docker_compose_up")
            docker_compose_up
            ;;
        "retry_main_command")
            retry_main_command
            ;;
        "postgres_health_check")
            postgres_health_check
            ;;
        "print_logs")
            print_service_logs
            ;;
        *)
            log_error "Unknown solution: $solution_name"
            return 1
            ;;
    esac
}

################################################################################
# Remediation Solutions
################################################################################

auto_language_command_remediation() {
    log_info "Attempting generic language/tool command remediation..."

    if [[ ! -f "$TEMP_OUTPUT" ]]; then
        log_error "No output log found for remediation"
        return 1
    fi

    # Determine tool commands to search for
    local main_tool=$(echo "$MAIN_COMMAND" | awk '{print $1}' | xargs basename 2>/dev/null)
    local tools=("$main_tool" "zig" "go" "cargo" "npm" "yarn" "pnpm" "bun" "deno" "composer" "pip" "poetry" "mix" "flutter" "git" "docker" "make" "dotnet" "rake")

    # Read output line by line
    local line
    while IFS= read -r line || [[ -n "$line" ]]; do
        for tool in "${tools[@]}"; do
            [[ -z "$tool" ]] && continue

            # Extract candidates
            local quoted_cmd=""
            if echo "$line" | grep -qE "['\"]${tool}[ '\"a-zA-Z0-9_.-]+['\"]"; then
                quoted_cmd=$(echo "$line" | grep -oE "['\"]${tool}[ '\"a-zA-Z0-9_.-]+['\"]" | head -1 | tr -d "'\"")
            fi

            local candidate_list=()
            if [[ -n "$quoted_cmd" ]]; then
                candidate_list+=("$quoted_cmd")
            fi

            if echo "$line" | grep -qE "\b${tool}\b"; then
                local unquoted=$(echo "$line" | grep -oE "\b${tool}\b[^\.\;\!\:\,\'\"]+" | head -1 | xargs 2>/dev/null)
                if [[ -n "$unquoted" ]]; then
                    candidate_list+=("$unquoted")
                fi
            fi

            for cand in "${candidate_list[@]}"; do
                read -ra words <<< "$cand"
                if [[ ${#words[@]} -le 1 ]]; then
                    continue
                fi

                local cmd_name="${words[0]}"
                if [[ "$cmd_name" != "$tool" ]]; then
                    continue
                fi

                local current_args=""
                for (( w=1; w<${#words[@]}; w++ )); do
                    local word="${words[$w]}"
                    word=$(echo "$word" | tr -d ".,;:!?'\"()")
                    [[ -z "$word" ]] && continue

                    current_args="$current_args $word"
                    local try_cmd="$cmd_name$current_args"

                    log_info "Executing generic remediation attempt: $try_cmd"
                    if eval "$try_cmd"; then
                        log_success "Generic remediation command succeeded: $try_cmd"
                        return 0
                    else
                        log_warning "Command failed: $try_cmd, attempting with next word..."
                    fi
                done
            done
        done
    done < "$TEMP_OUTPUT"

    log_error "No generic remediation command succeeded"
    return 1
}

start_docker_desktop() {
    log_info "Attempting to start Docker Desktop..."

    # macOS
    if command -v open &> /dev/null && [[ "$OSTYPE" == "darwin"* ]]; then
        open -a Docker
        sleep 3
        # Wait for Docker to be ready
        for i in {1..30}; do
            if docker info &>/dev/null; then
                log_success "Docker Desktop started and ready"
                return 0
            fi
            sleep 1
        done
    fi

    # Linux - try systemctl
    if command -v systemctl &> /dev/null; then
        sudo systemctl start docker 2>/dev/null
        sleep 2
        if docker info &>/dev/null; then
            log_success "Docker daemon started and ready"
            return 0
        fi
    fi

    # Windows/WSL
    if command -v wsl &> /dev/null; then
        wsl docker info &>/dev/null && return 0
    fi

    log_error "Failed to start Docker"
    return 1
}

start_docker_daemon() {
    log_info "Attempting to start Docker daemon..."

    if command -v dockerd &> /dev/null; then
        sudo dockerd &
        sleep 2
        if docker info &>/dev/null; then
            log_success "Docker daemon started"
            return 0
        fi
    fi

    return 1
}

docker_compose_up() {
    log_info "Running docker-compose up -d..."

    if ! command -v docker-compose &> /dev/null; then
        log_error "docker-compose not found"
        return 1
    fi

    # Check if docker-compose.yml exists
    if [[ ! -f "docker-compose.yml" ]] && [[ ! -f "docker-compose.yaml" ]]; then
        log_warning "docker-compose.yml not found in current directory"

        # Try to find it
        local compose_file=$(find . -maxdepth 3 -name "docker-compose.y*ml" -print -quit)
        if [[ -z "$compose_file" ]]; then
            log_error "Could not find docker-compose file"
            return 1
        fi

        log_info "Found docker-compose at: $compose_file"
        cd "$(dirname "$compose_file")" || return 1
    fi

    if docker-compose up -d; then
        log_success "docker-compose up completed successfully"

        # Wait for services to be healthy
        sleep 5

        # Check if postgres is ready
        if postgres_health_check; then
            log_success "PostgreSQL is ready"
            return 0
        else
            log_warning "PostgreSQL not ready yet, but docker-compose succeeded"
            return 0
        fi
    else
        log_error "docker-compose up failed"
        return 1
    fi
}

postgres_health_check() {
    log_info "Checking PostgreSQL health..."

    local max_attempts=10
    local attempt=0

    while [[ $attempt -lt $max_attempts ]]; do
        if docker-compose exec -T postgres pg_isready -U postgres &>/dev/null; then
            log_success "PostgreSQL is ready"
            return 0
        fi

        ((attempt++))
        log_info "Waiting for PostgreSQL... (attempt $attempt/$max_attempts)"
        sleep 2
    done

    log_warning "PostgreSQL health check timeout"
    return 1
}

retry_main_command() {
    log_info "Retrying main command: $@"
    sleep 2

    if eval "$MAIN_COMMAND"; then
        log_success "Main command succeeded after remediation"
        REMEDIATION_SUCCESSFUL=1
        touch "/tmp/supervisor-$$-success" 2>/dev/null || true
        return 0
    else
        log_error "Main command still failing"
        return 1
    fi
}

print_service_logs() {
    log_info "Printing service logs..."

    if command -v docker-compose &> /dev/null; then
        log_info "=== Docker Compose Logs ==="
        docker-compose logs --tail=50 2>/dev/null || true
    fi
}

################################################################################
# Output Monitoring
################################################################################

monitor_output() {
    local line

    while IFS= read -r line; do
        # Print line to user
        echo "$line"

        # Log to file
        echo "$line" >> "$TEMP_OUTPUT"

        # Check for errors
        if detect_error "$line"; then
            log_info "Error remediation in progress..."
        fi
    done
}

################################################################################
# Main Command Execution
################################################################################

execute_command() {
    MAIN_COMMAND="$@"

    log_info "Executing: $MAIN_COMMAND"

    # Execute command and capture output
    set +e
    eval "$MAIN_COMMAND" 2>&1 | tee -a "$TEMP_OUTPUT" | monitor_output
    local exit_code=${PIPESTATUS[0]}
    set -e

    if [[ $REMEDIATION_SUCCESSFUL -eq 1 ]] || [[ -f "/tmp/supervisor-$$-success" ]]; then
        rm -f "/tmp/supervisor-$$-success" 2>/dev/null || true
        return 0
    fi

    return $exit_code
}

################################################################################
# Entry Point
################################################################################

main() {
    if [[ $# -eq 0 ]]; then
        echo "Usage: $0 <command> [args...]"
        echo "Example: $0 make dev"
        echo "Example: $0 npm run dev"
        exit 1
    fi

    setup
    load_error_patterns

    log_info "Starting Healme"
    log_info "Command: $@"
    echo ""

    if execute_command "$@"; then
        log_success "Command completed successfully"
        exit 0
    else
        exit_code=$?
        log_error "Command failed with exit code: $exit_code"
        exit $exit_code
    fi
}

main "$@"
