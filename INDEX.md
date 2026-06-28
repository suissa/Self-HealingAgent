# ProjectSupervisor - File Index & Project Structure

Complete guide to every file in the project.

## Quick Navigation

| File | Purpose | Audience |
|------|---------|----------|
| **QUICKSTART.md** | Get started in 5 minutes | Everyone |
| **README.md** | Complete user guide | Users & Developers |
| **EXAMPLES.md** | Real-world use cases | Users |
| **ARCHITECTURE.md** | Technical design & internals | Developers |
| **project-supervisor.sh** | Main agent script | System |
| **error-patterns.conf** | Error pattern definitions | Configuration |
| **test-patterns.sh** | Pattern validation tool | Developers & Testing |
| **Makefile** | Convenience commands | CLI Users |

---

## Directory Structure

```
.supervisor/
├── README.md              ← Start here for full documentation
├── QUICKSTART.md         ← Start here for quick setup (5 min)
├── INDEX.md              ← You are here
├── EXAMPLES.md           ← Real-world scenarios
├── ARCHITECTURE.md       ← Technical deep dive
│
├── project-supervisor.sh ← Main agent (executable)
├── error-patterns.conf   ← Error → Solution mappings
├── test-patterns.sh      ← Pattern validator (executable)
├── Makefile             ← Convenient CLI commands
│
├── .gitignore           ← Git ignore list (logs, temp files)
└── .supervisor-logs/    ← Created on first run
    └── supervisor-*.log  ← Timestamped execution logs
```

---

## File Descriptions

### Documentation

#### `QUICKSTART.md` (5 min read)
**When:** You want to get started immediately.

**Contains:**
- 4-step installation
- Common errors & fixes
- Cheat sheet
- Pro tips

**Key Sections:**
1. Install (1 min)
2. Run (30 sec)
3. Verify (2 min)
4. Customize (1 min)

---

#### `README.md` (20 min read)
**When:** You want to understand the full system.

**Contains:**
- Overview & features
- How it works (4 stages)
- Configuration guide
- Available solutions
- Examples for different languages
- Advanced usage
- Architecture overview
- Troubleshooting guide

**Key Sections:**
- Quick Start (installation)
- How It Works (process flow)
- Configuration (error patterns)
- Available Solutions (list of handlers)
- Examples (Go, Node, Python, etc.)
- Advanced Usage (CI/CD, IDE integration)
- Troubleshooting (common issues)

---

#### `EXAMPLES.md` (30 min read)
**When:** You want copy-paste examples for your tech stack.

**Contains:**
- Go + PostgreSQL (Evolution)
- Node.js + Multiple Services
- Python + Django + PostgreSQL
- Custom pattern creation (step-by-step)
- Multi-stage remediation example
- Pattern testing strategies
- Best practices

**Key Sections:**
- Go + PostgreSQL
- Node.js + Multiple Services  
- Python + Django
- Adding Custom Patterns
- Complex Multi-Stage Scenarios
- Testing Your Patterns
- Best Practices

---

#### `ARCHITECTURE.md` (40 min read)
**When:** You want to extend the system or understand internals.

**Contains:**
- System overview diagram
- Core components deep dive
- Data flow diagrams
- Design decisions & rationale
- Performance characteristics
- Extensibility patterns
- Integration points
- Error handling strategy
- Testing strategy
- Security considerations
- Future enhancements

**Key Sections:**
- System Overview
- Core Components
- Extensibility Patterns
- Design Decisions
- Performance
- Integration Points
- Error Handling
- Testing
- Security
- Debugging Guide

---

#### `INDEX.md` (This file)
**When:** You need to find what file does what.

**Contains:**
- Navigation table
- Directory structure
- File descriptions
- Use case guide
- Development workflow

---

### Scripts

#### `project-supervisor.sh` (executable)
**The main agent** - Monitors output, detects errors, executes remediation.

**Size:** ~500 lines

**Usage:**
```bash
./project-supervisor.sh <command> [args...]
./project-supervisor.sh make dev
./project-supervisor.sh npm run dev
```

**Key Functions:**
```bash
setup()                          # Initialize logging & cleanup handlers
cleanup()                        # Cleanup temp files on exit
load_error_patterns()           # Load configuration
detect_error()                  # Match patterns against output
execute_remediation_pipeline()  # Run solution sequence
execute_solution()              # Dispatch to specific handler
monitor_output()                # Real-time output analysis
execute_command()               # Run user command with monitoring
main()                          # Entry point
```

**Key Features:**
- Real-time output monitoring
- Semantic error detection via regex
- Multi-stage remediation pipeline
- Structured logging
- Service health checks
- Signal handling (cleanup on Ctrl+C)
- Cross-platform Docker support

**Dependencies:** Bash 4+, standard Unix tools (grep, docker, etc.)

---

#### `error-patterns.conf` (configuration)
**Maps errors to solutions** - Defines what error triggers what remediation.

**Format:**
```
PATTERN_NAME | REGEX | CATEGORY | REMEDIATION_PIPELINE
```

**Example:**
```conf
postgres_startup_delay|failed to connect to.*postgres.*FATAL: the database system is starting up|external_service|start_docker_desktop,docker_compose_up,postgres_health_check,retry_main_command
```

**Fields:**
- **PATTERN_NAME** - Unique identifier (used in logs)
- **REGEX** - grep -E regex to match against output lines
- **CATEGORY** - Type: external_service, docker, network, file_system, dependency, config
- **REMEDIATION_PIPELINE** - Comma-separated solution names

**Solution Names:**
- `start_docker_desktop` - Start Docker Desktop (macOS/Windows)
- `start_docker_daemon` - Start Docker daemon (Linux)
- `docker_compose_up` - Run `docker-compose up -d`
- `postgres_health_check` - Wait for PostgreSQL readiness
- `retry_main_command` - Re-run original command
- `print_logs` - Show service logs

**How to Extend:**
1. Identify error message
2. Create regex pattern (test with `grep -E`)
3. Choose/implement solutions
4. Add line to error-patterns.conf
5. Test with `./test-patterns.sh`

---

#### `test-patterns.sh` (executable)
**Validates error patterns** - Tests regex matching without running full app.

**Size:** ~300 lines

**Usage:**
```bash
./test-patterns.sh              # Run all tests
./test-patterns.sh postgres     # Test postgres patterns
./test-patterns.sh --verbose    # Show details
```

**Test Categories:**
- PostgreSQL (connection, startup, etc.)
- Docker (not running, socket errors)
- Redis (connection refused, can't connect)
- Network (port in use, service unreachable)
- File System (permission denied, not found)
- Config (invalid config, missing env vars)
- Pattern File Validation

**Output:**
```
=== PostgreSQL Tests ===
✓ postgres_startup_delay
✓ postgres_connection_refused
...

=== Pattern File Validation ===
✓ Configuration file found
✓ Found 25 patterns
✓ All patterns are valid

=== Test Summary ===
Total tests: 25
Passed: 25
Failed: 0

All tests passed!
```

**Extending with New Tests:**
```bash
test_pattern "test_name" "regex_pattern" "test_input" 1
# 1 = should match, 0 = should not match
```

---

#### `Makefile` (build automation)
**Convenience commands** - Shortcuts for common tasks.

**Size:** ~60 lines

**Commands:**
```bash
make help                    # Show all commands
make setup                   # Initialize (make scripts executable)
make run-supervised         # Run with auto-healing: make run-supervised CMD='make dev'
make run-supervised-go      # Go project example: make run-supervised-go
make run-supervised-node    # Node.js example: make run-supervised-node
make run-supervised-python  # Python example: make run-supervised-python
make logs                   # Show latest log tail
make logs-all              # List all log files
make clean                 # Delete logs
make dev-watch             # Watch pattern file changes (needs inotifywait)
```

**Extending:**
```makefile
run-supervised-custom:
	./project-supervisor.sh your_custom_command
```

---

### Configuration Files

#### `.gitignore`
**Prevents accidental commits** - Logs, temp files, sensitive data.

**Ignores:**
- `.supervisor-logs/` - All log files (may contain PII)
- `*.tmp` - Temporary files
- IDE directories (`.vscode/`, `.idea/`)
- Environment files (`.env`, etc.)

**Why:** Log files contain connection strings, stack traces, and other sensitive data.

---

## Use Case Guide

### "I want to get started right now"
1. Read: `QUICKSTART.md` (5 min)
2. Run: `make setup` (30 sec)
3. Run: `./project-supervisor.sh make dev`

### "I want to understand what this does"
1. Read: `README.md` - Overview section (10 min)
2. Read: `README.md` - How It Works section (10 min)
3. Run: `./test-patterns.sh` (2 min)

### "I want to use it with my project"
1. Read: `QUICKSTART.md` (5 min)
2. Look at: `EXAMPLES.md` for your tech stack (10 min)
3. Copy error patterns from examples to `error-patterns.conf`
4. Test with: `./test-patterns.sh`
5. Run: `./project-supervisor.sh your_command`

### "I want to extend it with custom patterns"
1. Read: `README.md` - Configuration section (10 min)
2. Read: `EXAMPLES.md` - Adding Custom Patterns (10 min)
3. Edit: `error-patterns.conf`
4. Test: `./test-patterns.sh`
5. Run: `./project-supervisor.sh your_command`

### "I want to implement a custom solution"
1. Read: `ARCHITECTURE.md` - Extensibility Patterns (15 min)
2. Edit: `project-supervisor.sh` - add function to `execute_solution()`
3. Reference: `EXAMPLES.md` - Complex Example section
4. Test: `./test-patterns.sh --verbose`

### "I want to integrate with CI/CD"
1. Read: `README.md` - Advanced Usage section (10 min)
2. Read: `EXAMPLES.md` - Complex scenarios (15 min)
3. Copy `.supervisor` to your repo
4. Add to CI config (`.github/workflows/`, `.gitlab-ci.yml`, etc.)

### "I want to understand internals"
1. Read: `ARCHITECTURE.md` - System Overview (20 min)
2. Read: `ARCHITECTURE.md` - Core Components (20 min)
3. Read: `project-supervisor.sh` - source code (30 min)
4. Trace execution with: `bash -x ./project-supervisor.sh make dev`

---

## Development Workflow

### Adding a New Error Pattern

1. **Identify the error**
   ```bash
   ./project-supervisor.sh your_command 2>&1 | grep -i error
   ```

2. **Test the regex**
   ```bash
   ERROR_TEXT="your error message"
   PATTERN="your.*regex.*pattern"
   echo "$ERROR_TEXT" | grep -E "$PATTERN"
   ```

3. **Add to error-patterns.conf**
   ```conf
   my_pattern|your.*regex.*pattern|category|solution1,solution2
   ```

4. **Validate**
   ```bash
   ./test-patterns.sh --verbose
   ```

5. **Test in practice**
   ```bash
   ./project-supervisor.sh your_command
   ```

### Adding a New Solution

1. **Implement the function** in `project-supervisor.sh`
   ```bash
   my_solution() {
       log_info "Running my solution..."
       # Your logic here
       return $?
   }
   ```

2. **Add to execute_solution()** case statement
   ```bash
   "my_solution")
       my_solution
       ;;
   ```

3. **Use in pipeline** in `error-patterns.conf`
   ```conf
   my_error|pattern|category|my_solution,retry_main_command
   ```

4. **Test**
   ```bash
   ./project-supervisor.sh your_command
   ```

### Running Tests

```bash
# All tests
./test-patterns.sh

# Specific category
./test-patterns.sh postgres

# Verbose output
./test-patterns.sh --verbose

# Custom pattern test
echo "your error" | grep -E "your.*pattern"
```

### Debugging

```bash
# Enable trace mode
bash -x ./project-supervisor.sh make dev 2>&1 | tee debug.log

# View logs
tail -f .supervisor-logs/supervisor-*.log

# Test regex pattern
echo "error message" | grep -E "your.*regex"

# Check Docker status
docker ps
docker-compose ps
docker logs service_name
```

---

## File Statistics

| File | Lines | Purpose |
|------|-------|---------|
| project-supervisor.sh | ~500 | Main agent |
| error-patterns.conf | ~50 | Configuration |
| test-patterns.sh | ~300 | Testing |
| README.md | ~600 | Documentation |
| EXAMPLES.md | ~400 | Examples |
| ARCHITECTURE.md | ~400 | Technical docs |
| QUICKSTART.md | ~150 | Quick guide |
| Makefile | ~60 | Build commands |
| **Total** | **~2,500** | |

---

## Quick Links

- **Getting Started:** `QUICKSTART.md`
- **Full Guide:** `README.md`
- **Examples:** `EXAMPLES.md`
- **Technical Details:** `ARCHITECTURE.md`
- **Main Script:** `project-supervisor.sh`
- **Patterns:** `error-patterns.conf`
- **Testing:** `test-patterns.sh`

---

## Version History

**v1.0** (Current)
- Initial release
- Error pattern detection
- Remediation pipeline execution
- Docker auto-healing
- PostgreSQL health checks
- Structured logging
- Pattern testing framework

---

## Contributing

To improve ProjectSupervisor:

1. Identify improvement (new pattern, solution, or feature)
2. Create test case (in `test-patterns.sh` or `EXAMPLES.md`)
3. Implement feature
4. Update documentation
5. Submit with test results

---

## License

MIT - Use freely in personal and commercial projects

---

## Support

- **Documentation:** See files listed above
- **Examples:** `EXAMPLES.md` for your tech stack
- **Debugging:** `ARCHITECTURE.md` - Debugging Guide
- **Testing:** Run `./test-patterns.sh --verbose`
