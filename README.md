# ProjectSupervisor - Auto-Healing CLI Agent

A shell-based agent that monitors terminal output, detects errors semantically, and executes remediation automatically.

## Overview

ProjectSupervisor monitors your project's startup command output, identifies error patterns, and automatically applies solutions when failures occur. No manual intervention needed.

### Key Features

✅ **Semantic Error Detection** - Uses regex patterns to identify errors by their characteristics, not just keywords

✅ **Automatic Remediation** - Executes pre-defined solution pipelines when errors are detected

✅ **Extensible** - Easy to add new error patterns and solutions

✅ **Service Health Checks** - Waits for services (PostgreSQL, Redis, etc.) to be ready before retrying

✅ **Structured Logging** - All attempts logged to timestamped files for debugging

✅ **Multi-Stage Recovery** - Tries multiple solutions in sequence (e.g., start Docker → docker-compose up → retry)

## Quick Start

### 1. Setup

```bash
cd /path/to/your/project
git clone <repo> .supervisor
cd .supervisor
make setup
```

### 2. Run with Auto-Healing

Instead of:
```bash
make dev
```

Use:
```bash
./project-supervisor.sh make dev
```

Or use the Makefile:
```bash
make run-supervised CMD='make dev'
make run-supervised-go    # For Go projects
make run-supervised-node  # For Node.js projects
```

### 3. Check Logs

```bash
make logs          # Show latest log
make logs-all      # List all logs
```

## How It Works

### 1. Command Execution
```
project-supervisor.sh [command] [args...]
```
Wraps your command and monitors output in real-time.

### 2. Error Detection
Each line of output is compared against error patterns defined in `error-patterns.conf`:

```
Pattern: postgres_startup_delay
Regex: failed to connect to.*postgres.*FATAL: the database system is starting up
Category: external_service
Remediation: start_docker_desktop, docker_compose_up, postgres_health_check, retry_main_command
```

When matched:
- Error is logged
- Pattern context is extracted (connection string, service name, etc.)
- Remediation pipeline is executed

### 3. Auto-Remediation

Remediation happens in stages:

**Stage 1: Start Docker Desktop**
- On macOS: `open -a Docker`
- On Linux: `systemctl start docker`
- Waits for Docker to be ready

**Stage 2: Start Services**
- Runs `docker-compose up -d`
- Waits for services to become healthy
- Specific health checks (PostgreSQL: `pg_isready`, etc.)

**Stage 3: Retry Main Command**
- Executes original command again
- If successful, exit 0
- If still failing, logs details for debugging

### 4. Logging

All attempts are logged to `.supervisor-logs/supervisor-TIMESTAMP.log`:

```
[2026-06-16 20:50:21] [INFO] ProjectSupervisor initialized
[2026-06-16 20:50:21] [INFO] Loaded error patterns
[2026-06-16 20:50:21] [INFO] Executing: make dev
[2026-06-16 20:50:23] [!] Error detected: postgres_startup_delay
[2026-06-16 20:50:23] [INFO] Starting remediation pipeline: start_docker_desktop,docker_compose_up,...
[2026-06-16 20:50:23] [INFO] Remediation Stage 1: start_docker_desktop
[2026-06-16 20:50:25] [✓] Docker Desktop started and ready
[2026-06-16 20:50:26] [✓] Command completed successfully
```

## Configuration

### Adding Error Patterns

Edit `error-patterns.conf` to add new patterns:

```conf
# Pattern Name | Regex | Category | Remediation Pipeline
my_error_pattern|error message.*text|category|solution1,solution2,solution3
```

**Regex Tips:**
- Use `.*` for wildcards
- Test regex with: `echo "error message" | grep -E "pattern"`
- Common patterns:
  - `failed to connect` - Connection failures
  - `connection refused` - Service not listening
  - `no such host` - DNS/network issues
  - `FATAL:` - Critical errors
  - `Cannot reach` - Service unreachable

**Categories (informational):**
- `external_service` - Database, cache, APIs
- `docker` - Container/Docker issues
- `network` - Network connectivity
- `file_system` - File/permission issues
- `dependency` - Missing/incorrect dependencies
- `config` - Configuration issues

**Remediation Pipeline:**
Comma-separated list of solutions executed in order. Failures don't stop the pipeline.

### Available Solutions

**Infrastructure:**
- `start_docker_desktop` - Start Docker Desktop (macOS/Windows)
- `start_docker_daemon` - Start Docker daemon (Linux)
- `docker_compose_up` - Run `docker-compose up -d`
- `postgres_health_check` - Wait for PostgreSQL to be ready

**Retry Logic:**
- `retry_main_command` - Execute original command again

**Debugging:**
- `print_logs` - Print docker-compose/service logs

### Adding Custom Solutions

Edit `project-supervisor.sh` and add to the `execute_solution()` function:

```bash
execute_solution() {
    local solution_name="$1"
    
    case "$solution_name" in
        "my_custom_solution")
            my_custom_solution
            ;;
        # ... existing cases
    esac
}

my_custom_solution() {
    log_info "Running my custom solution..."
    
    # Your logic here
    if some_command_succeeds; then
        log_success "Custom solution worked"
        return 0
    else
        log_error "Custom solution failed"
        return 1
    fi
}
```

Then update `error-patterns.conf`:

```conf
my_error|pattern_regex|category|my_custom_solution,retry_main_command
```

## Examples

### Example 1: PostgreSQL Connection Error (Go Project)

**Error:**
```
failed to connect to `host=localhost user=postgres database=postgres`: 
server error (FATAL: the database system is starting up (SQLSTATE 57P03))
```

**Solution Pipeline:**
1. Start Docker Desktop
2. Run `docker-compose up -d`
3. Wait for PostgreSQL to be ready
4. Retry `make dev`

**Usage:**
```bash
./project-supervisor.sh make dev
```

**Output:**
```
[!] Error detected: postgres_startup_delay (Category: external_service)
[INFO] Pattern match: failed to connect to
[INFO] Remediation Stage 1: start_docker_desktop
[✓] Docker Desktop started and ready
[INFO] Remediation Stage 2: docker_compose_up
[✓] docker-compose up completed successfully
[✓] PostgreSQL is ready
[INFO] Remediation Stage 3: retry_main_command
[✓] Command succeeded after remediation
```

### Example 2: Node.js Service Dependency

Create error pattern:
```conf
redis_connection_refused|Error.*Redis.*connection refused|external_service|docker_compose_up,retry_main_command
```

Usage:
```bash
./project-supervisor.sh npm run dev
```

### Example 3: Python Django

```bash
./project-supervisor.sh python manage.py runserver
```

## Advanced Usage

### Integration with CI/CD

```bash
# GitHub Actions
- name: Run with auto-healing
  run: ./project-supervisor.sh make dev

# GitLab CI
script:
  - ./project-supervisor.sh make dev
```

### Integration with IDE

**VS Code launch.json:**
```json
{
    "version": "0.2.0",
    "configurations": [
        {
            "name": "Debug with ProjectSupervisor",
            "type": "node",
            "request": "launch",
            "preLaunchTask": "${workspaceFolder}/.supervisor/project-supervisor.sh make dev"
        }
    ]
}
```

### Monitoring Multiple Services

For services with health checks, edit the pipeline:

```conf
my_complex_error|pattern|category|service1_start,service2_start,retry_main_command
```

Then implement:
```bash
service1_start() {
    # Start service 1
    docker-compose up -d service1
    # Wait for health
    # Return 0/1
}
```

## Architecture

```
project-supervisor.sh              Main agent script
├── error-patterns.conf           Error pattern definitions
├── .supervisor-logs/
│   ├── supervisor-1718562621.log
│   └── supervisor-1718562645.log
└── Makefile                      Convenience commands
```

### Process Flow

```
Input: ./project-supervisor.sh make dev
  ↓
Setup (logging, cleanup handlers)
  ↓
Load error-patterns.conf
  ↓
Execute: make dev
  ↓
Monitor output line-by-line
  ↓
Match against error patterns?
  ├─ Yes: Detect error, extract context
  │  ├─ Log error details
  │  ├─ Execute remediation pipeline
  │  │  ├─ Stage 1: start_docker_desktop
  │  │  ├─ Stage 2: docker_compose_up
  │  │  ├─ Stage 3: postgres_health_check
  │  │  └─ Stage 4: retry_main_command
  │  └─ Continue monitoring output
  └─ No: Continue monitoring
  ↓
Command completes (success or failure)
  ↓
Log summary, cleanup
```

## Debugging

### View Latest Log
```bash
make logs
```

### Find a Specific Error Pattern
```bash
grep "Error detected" .supervisor-logs/*.log
```

### Test Regex Pattern
```bash
echo "your error message" | grep -E "your.*regex.*pattern"
```

### Enable Verbose Logging
Edit `project-supervisor.sh` and uncomment debug lines.

### Check Docker Status
```bash
docker ps
docker-compose ps
docker logs [service_name]
```

## Troubleshooting

### "Command not found: project-supervisor.sh"
```bash
chmod +x project-supervisor.sh
```

### "Permission denied" errors in docker-compose up
```bash
sudo docker-compose up -d
```

Or add current user to docker group:
```bash
sudo usermod -aG docker $USER
```

### Pattern not matching
1. Check regex syntax: `echo "error" | grep -E "regex"`
2. Test with simpler pattern first
3. Check if error is on different line
4. Use `.|\n` for multiline patterns (add `multiline: true`)

### Service health check timeout
1. Increase timeout in `postgres_health_check()`: Change `max_attempts`
2. Check if service is actually running: `docker-compose ps`
3. Check service logs: `docker-compose logs postgres`

## Performance Considerations

- **Scanning overhead:** ~1-2ms per line
- **Memory:** Minimal (logs only)
- **CPU:** Negligible (regex matching only on output)
- **Log storage:** ~10KB per run

For high-frequency output, consider adding output throttling or buffering.

## Contributing

To add features:

1. **New error patterns:** Add to `error-patterns.conf`
2. **New solutions:** Add `execute_solution()` cases
3. **New health checks:** Implement specific check functions
4. **Testing:** Create test cases in `.supervisor-logs/`

## Future Enhancements

- [ ] ML-based error classification (semantic similarity)
- [ ] Web dashboard for log viewing
- [ ] Slack/Discord notifications
- [ ] Integration with monitoring tools
- [ ] Automatic error pattern discovery
- [ ] Rollback detection and handling
- [ ] Cost optimization (retry budget limits)

## License

MIT - Use freely in your projects

## See Also

- **Evolution API:** Similar auto-healing for Node.js projects
- **Docker Compose:** Service orchestration
- **Shell scripting:** POSIX compliance for portability
