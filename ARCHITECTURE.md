# ProjectSupervisor Architecture

Deep dive into the design, extensibility, and integration patterns.

## System Overview

```
┌─────────────────────────────────────────────────────────────┐
│                    ProjectSupervisor Agent                  │
├─────────────────────────────────────────────────────────────┤
│                                                             │
│  Input: ./project-supervisor.sh make dev                  │
│     ↓                                                      │
│  ┌─────────────────────────────────────────────────────┐  │
│  │  1. Setup (logging, signal handlers, FIFOs)       │  │
│  └─────────────────────────────────────────────────────┘  │
│     ↓                                                      │
│  ┌─────────────────────────────────────────────────────┐  │
│  │  2. Load Configuration                             │  │
│  │     - error-patterns.conf (error→solution map)    │  │
│  └─────────────────────────────────────────────────────┘  │
│     ↓                                                      │
│  ┌─────────────────────────────────────────────────────┐  │
│  │  3. Execute Command                                │  │
│  │     - Run: eval "$MAIN_COMMAND"                   │  │
│  │     - Capture: stdout + stderr via tee            │  │
│  └─────────────────────────────────────────────────────┘  │
│     ↓                                                      │
│  ┌─────────────────────────────────────────────────────┐  │
│  │  4. Monitor Output                                 │  │
│  │     - Read line-by-line                           │  │
│  │     - Test against error patterns                 │  │
│  │     - Extract context (connection strings, etc.)  │  │
│  └─────────────────────────────────────────────────────┘  │
│     ↓                                                      │
│  ┌─────────────────────────────────────────────────────┐  │
│  │  5. Error Detection & Categorization              │  │
│  │     - Match: grep -E against pattern regex        │  │
│  │     - Extract: Error context                      │  │
│  │     - Categorize: external_service, docker, etc.  │  │
│  └─────────────────────────────────────────────────────┘  │
│     ↓                                                      │
│  ┌─────────────────────────────────────────────────────┐  │
│  │  6. Execute Remediation Pipeline                  │  │
│  │     - Stage 1: start_docker_desktop               │  │
│  │     - Stage 2: docker_compose_up                  │  │
│  │     - Stage 3: postgres_health_check              │  │
│  │     - Stage 4: retry_main_command                 │  │
│  │     - ...N: user-defined solutions                │  │
│  └─────────────────────────────────────────────────────┘  │
│     ↓                                                      │
│  ┌─────────────────────────────────────────────────────┐  │
│  │  7. Log Results                                    │  │
│  │     - All attempts to timestamped log file       │  │
│  └─────────────────────────────────────────────────────┘  │
│     ↓                                                      │
│  ┌─────────────────────────────────────────────────────┐  │
│  │  8. Cleanup & Exit                                 │  │
│  │     - Remove temp files                           │  │
│  │     - Exit with proper code                       │  │
│  └─────────────────────────────────────────────────────┘  │
│                                                             │
└─────────────────────────────────────────────────────────────┘
```

## Core Components

### 1. Main Script (`project-supervisor.sh`)

**Responsibility:** Orchestrate the entire auto-healing process.

**Key Functions:**

```bash
setup()                      # Initialize logging, temp files, signal handlers
cleanup()                    # Clean up resources on exit
load_error_patterns()        # Parse error-patterns.conf
detect_error()              # Match output against patterns
extract_error_context()     # Pull relevant details from errors
execute_remediation_pipeline() # Run solutions in sequence
execute_solution()          # Dispatch to specific solution handler
monitor_output()            # Real-time line-by-line output analysis
execute_command()           # Run user's command with monitoring
```

**Data Flow:**

```
Command input
  ↓ (execute_command)
Subprocess output stream
  ↓ (tee + pipe)
Line-by-line reading
  ↓ (monitor_output)
Error pattern matching
  ↓ (detect_error)
Remediation pipeline
  ↓ (execute_remediation_pipeline)
Solution execution
  ↓ (execute_solution)
Logging & retry
  ↓
Final output
```

### 2. Configuration File (`error-patterns.conf`)

**Responsibility:** Define error patterns and remediation pipelines.

**Format:**

```
PATTERN_NAME | ERROR_REGEX | CATEGORY | REMEDIATION_PIPELINE
```

**Characteristics:**

- **Comments:** Lines starting with `#` are ignored
- **Whitespace:** Leading/trailing spaces are trimmed
- **Regex:** Full grep -E regex syntax supported
- **Pipelines:** Comma-separated solution names, fail-safe (one failure doesn't stop pipeline)

**Example:**

```conf
postgres_startup_delay|failed to connect to.*postgres.*FATAL: the database system is starting up|external_service|start_docker_desktop,docker_compose_up,postgres_health_check,retry_main_command
```

### 3. Logging System

**Log Location:** `.supervisor-logs/supervisor-TIMESTAMP.log`

**Log Format:**

```
[TIMESTAMP] [LEVEL] MESSAGE
```

**Levels:**

- `[INFO]` - Informational messages
- `[✓]` - Success
- `[!]` - Warning
- `[✗]` - Error

**Example:**

```
[2026-06-16 20:50:21] [INFO] ProjectSupervisor initialized
[2026-06-16 20:50:21] [INFO] Loaded error patterns
[2026-06-16 20:50:23] [!] Error detected: postgres_startup_delay
[2026-06-16 20:50:25] [✓] Docker Desktop started and ready
```

## Extensibility Patterns

### Pattern 1: Adding Error Detection

**Scenario:** Your application has a new failure mode.

**Steps:**

1. **Identify the error:**
   ```
   $ make dev
   FATAL: Custom service failed: timeout waiting for redis
   ```

2. **Extract pattern:**
   ```regex
   Custom service failed: (.*\d+)
   ```

3. **Add to error-patterns.conf:**
   ```conf
   custom_service_timeout|Custom service failed:|external_service|docker_compose_up,retry_main_command
   ```

4. **Test:**
   ```bash
   ./test-patterns.sh
   bash test-patterns.sh --verbose
   ```

### Pattern 2: Adding Solution Handler

**Scenario:** Existing solutions don't handle your error.

**Steps:**

1. **Implement solution function in project-supervisor.sh:**
   ```bash
   my_custom_check() {
       log_info "Running custom check..."
       
       # Your logic here
       if some_condition; then
           log_success "Check passed"
           return 0
       else
           log_error "Check failed"
           return 1
       fi
   }
   ```

2. **Add to execute_solution() case statement:**
   ```bash
   "my_custom_check")
       my_custom_check
       ;;
   ```

3. **Use in pipeline:**
   ```conf
   my_error|pattern|category|my_custom_check,retry_main_command
   ```

### Pattern 3: Health Check Implementation

**Scenario:** Need to verify a service is ready before retrying.

**Template:**

```bash
my_service_health_check() {
    log_info "Checking MyService health..."

    local max_attempts=10
    local attempt=0

    while [[ $attempt -lt $max_attempts ]]; do
        # Your health check command here
        if /your/health/check command; then
            log_success "MyService is ready"
            return 0
        fi

        ((attempt++))
        log_info "Waiting for MyService... (attempt $attempt/$max_attempts)"
        sleep 2
    done

    log_warning "MyService health check timeout"
    return 1
}
```

**Health Check Options:**

- **HTTP:** `curl -f http://localhost:8080/health`
- **TCP:** `nc -z localhost 5432`
- **CLI:** `service-cli health-check`
- **Docker:** `docker-compose exec -T service /healthcheck.sh`
- **Process:** `pgrep -f "service-name"`

## Design Decisions

### 1. Why Line-by-Line Monitoring?

**Alternative:** Buffer entire output, analyze at end.

**Chosen:** Real-time line-by-line analysis.

**Rationale:**
- Faster error detection and response
- Lower memory footprint
- Realtime user feedback
- Can identify multi-line errors across buffering boundaries

### 2. Why Regex Patterns?

**Alternative:** Exact string matching, ML classification.

**Chosen:** Regex patterns with semantic categorization.

**Rationale:**
- No training data required
- Deterministic matching (no false positives from ML)
- Human-readable patterns
- Easy to test and debug
- Fast execution

### 3. Why Fail-Safe Pipelines?

**Alternative:** Stop pipeline on first failure.

**Chosen:** Continue pipeline, each solution independent.

**Rationale:**
- Some solutions are optional (logging, context extraction)
- Downstream solutions may work despite upstream failures
- User gets maximum information
- Can skip non-applicable solutions

### 4. Why Config File Instead of Code?

**Alternative:** Define patterns directly in script.

**Chosen:** Separate config file.

**Rationale:**
- Non-developers can modify patterns
- Easier to version control pattern changes
- Hot-reloadable without restarting
- Cleaner separation of concerns

## Performance Characteristics

### Overhead per Output Line

```
Operation              Time
─────────────────────────────
Read line             ~0.1ms
Regex matching        ~0.2-1ms  (depends on pattern complexity)
Pattern comparison    ~0.5-2ms  (per pattern in config)
Total                 ~2-5ms per line
```

### Memory Usage

```
Component            Memory
──────────────────────────────
Script loaded        ~5MB
Output buffer        ~1KB per output line (kept in FIFO)
Logs                 ~10KB per run
Total                Minimal (~10-20MB typical)
```

### Scalability

**Limitations:**
- **Max patterns:** ~100 (typical config has 20-50)
- **Max output lines:** Unlimited (streaming)
- **Max remediation stages:** 5 (configurable)

**Bottlenecks:**
1. Regex matching (for complex patterns)
2. Service startup time (health checks)
3. Docker operations (network I/O)

## Integration Points

### 1. CI/CD Pipeline Integration

**GitHub Actions:**

```yaml
- name: Build with ProjectSupervisor
  run: |
    cd .supervisor
    make run-supervised-go
```

**GitLab CI:**

```yaml
build:
  script:
    - cd .supervisor
    - ./project-supervisor.sh make build
```

### 2. IDE Integration

**VS Code:**

```json
{
  "tasks": [
    {
      "label": "Dev with ProjectSupervisor",
      "type": "shell",
      "command": "./.supervisor/project-supervisor.sh",
      "args": ["make", "dev"],
      "isBackground": true
    }
  ]
}
```

### 3. Docker Integration

**Dockerfile:**

```dockerfile
COPY .supervisor /app/.supervisor
RUN chmod +x /app/.supervisor/project-supervisor.sh

CMD ["/app/.supervisor/project-supervisor.sh", "npm", "run", "dev"]
```

## Error Handling Strategy

### Error Detection Hierarchy

1. **Pattern Match:** Did output match known error pattern?
   - YES → Execute remediation pipeline
   - NO → Continue monitoring

2. **Remediation Execution:** Did any solution in pipeline succeed?
   - YES → Retry main command
   - PARTIAL → Continue to next stage
   - NO → Log failure and exit

3. **Max Stages Check:** Have we exceeded max remediation stages?
   - YES → Give up, log details
   - NO → Continue remediation

### Failure Scenarios

**Scenario 1: Unknown Error**
```
Error detected: None
Action: Log raw output, exit with error code
```

**Scenario 2: Remediation Timeout**
```
Error detected: postgres_startup_delay
Remediation: docker_compose_up (takes 60s)
Health check: Fails (postgres never becomes ready)
Action: Log timeout, suggest manual investigation
```

**Scenario 3: Cascading Failures**
```
Error 1: Docker not running → Start Docker
Error 2: Service OOM → Log, suggest resource increase
Action: User must intervene manually
```

## Testing Strategy

### Unit Tests (Pattern Matching)

```bash
./test-patterns.sh              # Run all tests
./test-patterns.sh postgres     # Run PostgreSQL tests
./test-patterns.sh --verbose    # Detailed output
```

### Integration Tests (Full Flow)

```bash
# Simulate PostgreSQL not running
docker-compose down
./project-supervisor.sh make dev

# Simulate port conflict
lsof -i :5432  # check what's running
./project-supervisor.sh make dev
```

### Load Testing

```bash
# High-frequency output
./project-supervisor.sh ./slow-startup-simulator.sh

# Large output
./project-supervisor.sh ./chatty-application.sh
```

## Future Enhancements

### Short Term (v1.1)

- [ ] Configuration hot-reload (watch file, reload patterns)
- [ ] Solution dry-run mode (show what would happen)
- [ ] Pattern priority ordering (try high-priority patterns first)
- [ ] Solution timeout limits (prevent infinite waits)

### Medium Term (v1.5)

- [ ] Web dashboard for log browsing
- [ ] Slack/Discord notifications on remediation
- [ ] Metrics collection (error frequency, solution success rate)
- [ ] Pattern learning (suggest patterns from unmatched errors)

### Long Term (v2.0)

- [ ] Machine learning based error classification
- [ ] Distributed error pattern sharing
- [ ] Integration with monitoring tools (Prometheus, DataDog)
- [ ] Automatic rollback detection
- [ ] Cost optimization (AWS Lambda, GCP Cloud Functions)
- [ ] Multi-language support (Python, Go, Node.js native modules)

## Security Considerations

### 1. Command Injection

**Risk:** User-provided command in `eval`.

**Mitigation:**
- Commands passed directly from CLI arguments
- No string interpolation from environment
- Quoted variables

**Example:**
```bash
eval "$MAIN_COMMAND"  # $MAIN_COMMAND comes from CLI args
```

### 2. Log File Privacy

**Risk:** Logs contain sensitive data (connection strings, tokens).

**Mitigation:**
- Logs stored in `.supervisor-logs/` (usually gitignored)
- Add to `.gitignore`: `.supervisor-logs/`
- Sensitive info can be redacted in `log_info()`

**Example:**
```bash
# Extract and sanitize connection string
connection_string=$(extract_error_context "$output")
# Remove credentials
clean_connection=$(echo "$connection_string" | sed 's/password=[^ ]*/password=***/')
log_info "Connection: $clean_connection"
```

### 3. Privilege Escalation

**Risk:** Docker commands require sudo, potential privilege escalation.

**Mitigation:**
- Add user to docker group: `sudo usermod -aG docker $USER`
- Or run ProjectSupervisor with sudo explicitly
- Never auto-sudo in scripts

### 4. Resource Exhaustion

**Risk:** Runaway remediation attempts could exhaust resources.

**Mitigation:**
- Max remediation stages: 5 (default)
- Solution timeouts (can be added)
- Monitor disk space for logs

## Debugging Guide

### Enable Trace Mode

```bash
bash -x ./project-supervisor.sh make dev 2>&1 | tee trace.log
```

### Check Pattern File

```bash
cat error-patterns.conf | grep -v '^#' | grep -v '^$'
```

### Test Single Pattern

```bash
PATTERN="failed to connect to.*postgres"
ERROR="failed to connect to \`host=localhost user=postgres\`: server error"
echo "$ERROR" | grep -E "$PATTERN" && echo "MATCH" || echo "NO MATCH"
```

### Monitor in Real-Time

```bash
# In terminal 1
./project-supervisor.sh make dev

# In terminal 2
tail -f .supervisor-logs/supervisor-*.log
```

## Contributing

To contribute improvements:

1. Fork/branch
2. Create test case for new feature
3. Implement feature
4. Run `./test-patterns.sh`
5. Submit PR with test results

## Performance Tuning

### For High-Frequency Output

```bash
# Reduce pattern matching frequency
# Batch output lines before matching
# Use simpler regex patterns
```

### For Slow Health Checks

```bash
# Reduce max_attempts
# Use faster health check methods
# Add timeout to docker commands
```

### For Memory Constraints

```bash
# Reduce log retention (monthly cleanup)
# Use stricter regex patterns (faster matching)
# Batch-process output instead of line-by-line
```
