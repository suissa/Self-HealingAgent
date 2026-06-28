# ProjectSupervisor - Quick Start (5 minutes)

Get ProjectSupervisor running in your project RIGHT NOW.

## Step 1: Install (1 minute)

```bash
# Clone or copy .supervisor to your project
cp -r .supervisor /path/to/your/project/
cd /path/to/your/project/.supervisor

# Make scripts executable
chmod +x project-supervisor.sh test-patterns.sh

# Done! No dependencies, pure bash
```

## Step 2: Run Your Command with Auto-Healing (30 seconds)

### Before:
```bash
make dev
# Crashes on missing PostgreSQL
```

### After:
```bash
./project-supervisor.sh make dev
# Auto-detects error, starts Docker, retries ✓
```

**That's it!** ProjectSupervisor now handles your startup errors.

## Step 3: Verify It Works (2 minutes)

### Test the patterns:
```bash
./test-patterns.sh
```

**Expected output:**
```
=== PostgreSQL Tests ===
✓ postgres_startup_delay
✓ postgres_connection_refused
✓ postgres_no_such_host
✓ postgres_false_positive_avoided

=== Docker Tests ===
✓ docker_not_running
✓ docker_socket_error

[...more tests...]

=== Test Summary ===
Total tests: 25
Passed: 25
Failed: 0

All tests passed!
```

## Step 4: Customize for Your Project (1 minute)

### View your errors:
```bash
./project-supervisor.sh make dev 2>&1 | grep -i error
```

### Add custom patterns:

Edit `error-patterns.conf` and add lines like:

```conf
# Your custom error
my_error_pattern|your error text here|category|docker_compose_up,retry_main_command
```

### Supported commands:

```bash
# Go/Make
./project-supervisor.sh make dev

# Node.js
./project-supervisor.sh npm run dev

# Python
./project-supervisor.sh python manage.py runserver

# Ruby
./project-supervisor.sh bundle exec rails server

# Docker
./project-supervisor.sh docker-compose up
```

## Common Errors & Fixes

### ✗ "Permission denied"
```bash
chmod +x project-supervisor.sh
```

### ✗ "No such file or directory: error-patterns.conf"
Make sure you're in the `.supervisor` directory:
```bash
cd .supervisor
./project-supervisor.sh make dev
```

### ✗ "docker: command not found"
Install Docker: https://www.docker.com/get-started

### ✗ Pattern not matching my error
Test your pattern:
```bash
# Your error message here:
ERROR="your error text"

# Your pattern regex:
PATTERN="your.*pattern"

echo "$ERROR" | grep -E "$PATTERN"
# If no output = pattern doesn't match, fix regex
```

## View Logs

```bash
# Show latest run
./project-supervisor.sh make dev

# Details in
cat .supervisor-logs/supervisor-*.log | tail -50

# Or use Makefile
make logs
```

## Next Steps

- 📖 Read `README.md` for full documentation
- 🔧 Check `EXAMPLES.md` for real-world scenarios
- 🏗️ See `ARCHITECTURE.md` for deep dive
- 🧪 Run `./test-patterns.sh` to validate patterns

## Cheat Sheet

| Task | Command |
|------|---------|
| Run with auto-healing | `./project-supervisor.sh make dev` |
| Test patterns | `./test-patterns.sh` |
| View logs | `make logs` or `cat .supervisor-logs/*.log` |
| Run tests (verbose) | `./test-patterns.sh --verbose` |
| Test PostgreSQL patterns only | `./test-patterns.sh postgres` |
| Clean logs | `make clean` |
| Set up | `make setup` |

## Real Example: Go + PostgreSQL

### Problem:
```
$ make dev
failed to connect to `host=localhost user=postgres database=postgres`:
server error (FATAL: the database system is starting up (SQLSTATE 57P03))
exit status 1
```

### Solution:
```bash
./project-supervisor.sh make dev
```

**Auto-healing steps:**
1. ✓ Detects PostgreSQL startup delay error
2. ✓ Starts Docker Desktop
3. ✓ Runs `docker-compose up -d`
4. ✓ Waits for PostgreSQL to be ready
5. ✓ Retries `make dev`
6. ✓ Success!

### Logs:
```
[INFO] Error detected: postgres_startup_delay
[✓] Docker Desktop started and ready
[✓] docker-compose up completed successfully
[✓] PostgreSQL is ready
[✓] Command succeeded after remediation
```

## Verify Installation

```bash
# Should show no errors
ls -la
# ├── project-supervisor.sh
# ├── error-patterns.conf
# ├── test-patterns.sh
# ├── Makefile
# ├── README.md
# ├── EXAMPLES.md
# ├── ARCHITECTURE.md
# └── .supervisor-logs/ (created on first run)

# All scripts should be executable
file *.sh
# project-supervisor.sh: Bourne-Again shell script
# test-patterns.sh: Bourne-Again shell script
```

## Pro Tips

**Tip 1:** Keep ProjectSupervisor in source control
```bash
git add .supervisor/
git commit -m "feat: add ProjectSupervisor for auto-healing"
```

**Tip 2:** Create team-specific patterns
```conf
# Add patterns for YOUR project's common errors
our_service_error|Our service failed|external_service|docker_compose_up,retry_main_command
```

**Tip 3:** Integration with CI/CD
```yaml
# GitHub Actions
- name: Run with ProjectSupervisor
  run: ./.supervisor/project-supervisor.sh make dev
```

**Tip 4:** Add to Makefile
```makefile
dev-supervised:
	./.supervisor/project-supervisor.sh make dev
```

Then: `make dev-supervised`

**Tip 5:** Watch logs live
```bash
# Terminal 1
./project-supervisor.sh make dev

# Terminal 2
tail -f .supervisor-logs/supervisor-*.log
```

## Getting Help

1. **Check logs:** `.supervisor-logs/supervisor-*.log`
2. **Test patterns:** `./test-patterns.sh --verbose`
3. **Read docs:** `README.md`, `EXAMPLES.md`
4. **Debug regex:** Use `grep -E` to test patterns
5. **Check Docker:** `docker ps`, `docker-compose ps`

## What's Next?

- [ ] Run `./project-supervisor.sh make dev`
- [ ] Check logs with `make logs`
- [ ] Read `EXAMPLES.md` for your tech stack
- [ ] Customize `error-patterns.conf` for your errors
- [ ] Share with your team!

---

**Questions?** Check the full documentation:
- `README.md` - Complete guide
- `EXAMPLES.md` - Real-world scenarios
- `ARCHITECTURE.md` - Technical deep dive
