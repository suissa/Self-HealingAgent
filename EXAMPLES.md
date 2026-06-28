# ProjectSupervisor Examples

Real-world examples for different project types and error scenarios.

## Table of Contents

1. [Go + PostgreSQL (Evolution)](#go--postgresql-evolution)
2. [Node.js + Multiple Services](#nodejs--multiple-services)
3. [Python + Django + PostgreSQL](#python--django--postgresql)
4. [Adding Custom Patterns](#adding-custom-patterns)

---

## Go + PostgreSQL (Evolution)

### Scenario

Running `make dev` for Evolution (Go) project with PostgreSQL database.

### Error Pattern

```conf
# In error-patterns.conf
postgres_startup_delay|failed to connect to.*postgres.*FATAL: the database system is starting up|external_service|start_docker_desktop,docker_compose_up,postgres_health_check,retry_main_command
```

### Docker Setup

```yaml
# docker-compose.yml
version: '3.8'

services:
  postgres:
    image: postgres:15
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: postgres
    ports:
      - "5432:5432"
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres"]
      interval: 5s
      timeout: 5s
      retries: 5
```

### Usage

```bash
# Method 1: Direct
./project-supervisor.sh make dev

# Method 2: Via Makefile
make run-supervised-go

# Method 3: With custom timeout
timeout 120 ./project-supervisor.sh make dev
```

### What Happens

1. **First attempt fails:**
   ```
   failed to connect to `host=localhost user=postgres database=postgres`: 
   server error (FATAL: the database system is starting up (SQLSTATE 57P03))
   exit status 1
   ```

2. **ProjectSupervisor detects error:**
   ```
   [!] Error detected: postgres_startup_delay
   [INFO] Pattern match: failed to connect to
   [INFO] Starting remediation pipeline: start_docker_desktop,docker_compose_up,...
   ```

3. **Stage 1: Start Docker**
   ```
   [INFO] Attempting to start Docker Desktop...
   [✓] Docker Desktop started and ready
   ```

4. **Stage 2: Start Services**
   ```
   [INFO] Running docker-compose up -d...
   [✓] docker-compose up completed successfully
   [✓] PostgreSQL is ready
   ```

5. **Stage 3: Retry Command**
   ```
   [INFO] Retrying main command: make dev
   [✓] Command succeeded after remediation
   ```

### Logs

```
[2026-06-16 20:50:21] [INFO] ProjectSupervisor initialized
[2026-06-16 20:50:21] [INFO] Logs: .supervisor-logs/supervisor-1718562621.log
[2026-06-16 20:50:21] [INFO] Starting ProjectSupervisor
[2026-06-16 20:50:21] [INFO] Command: make dev
[2026-06-16 20:50:23] [!] Error detected: postgres_startup_delay
[2026-06-16 20:50:23] [INFO] Starting remediation pipeline: start_docker_desktop,docker_compose_up,postgres_health_check,retry_main_command
[2026-06-16 20:50:23] [INFO] Remediation Stage 1: start_docker_desktop
[2026-06-16 20:50:25] [✓] Docker Desktop started and ready
[2026-06-16 20:50:25] [INFO] Remediation Stage 2: docker_compose_up
[2026-06-16 20:50:27] [✓] docker-compose up completed successfully
[2026-06-16 20:50:27] [INFO] Checking PostgreSQL health...
[2026-06-16 20:50:32] [✓] PostgreSQL is ready
[2026-06-16 20:50:32] [INFO] Remediation Stage 3: retry_main_command
[2026-06-16 20:50:34] [✓] Main command succeeded after remediation
[2026-06-16 20:50:34] [✓] Command completed successfully
```

---

## Node.js + Multiple Services

### Scenario

Node.js application depending on Redis, PostgreSQL, and RabbitMQ.

### Error Patterns

```conf
# Redis
redis_connection_refused|Error.*Redis.*connection refused|external_service|docker_compose_up,retry_main_command
redis_cannot_connect|Cannot connect to Redis at|external_service|docker_compose_up,retry_main_command

# PostgreSQL
postgres_connection_refused|failed to connect to.*postgres.*connection refused|external_service|docker_compose_up,postgres_health_check,retry_main_command

# RabbitMQ
rabbitmq_connection_failed|Cannot connect to RabbitMQ|external_service|docker_compose_up,retry_main_command

# Port conflicts
port_already_in_use|Address already in use|config|print_logs
```

### Docker Setup

```yaml
# docker-compose.yml
version: '3.8'

services:
  postgres:
    image: postgres:15
    environment:
      POSTGRES_USER: user
      POSTGRES_PASSWORD: pass
      POSTGRES_DB: myapp
    ports:
      - "5432:5432"
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U user"]
      interval: 5s
      timeout: 5s
      retries: 5

  redis:
    image: redis:7-alpine
    ports:
      - "6379:6379"
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 5s
      timeout: 5s
      retries: 5

  rabbitmq:
    image: rabbitmq:3.12-management
    environment:
      RABBITMQ_DEFAULT_USER: guest
      RABBITMQ_DEFAULT_PASS: guest
    ports:
      - "5672:5672"
      - "15672:15672"
    healthcheck:
      test: ["CMD", "rabbitmq-diagnostics", "-q", "ping"]
      interval: 5s
      timeout: 5s
      retries: 5
```

### Usage

```bash
./project-supervisor.sh npm run dev

# Or via Makefile
make run-supervised-node
```

### Expected Flow

```
Error: Cannot connect to Redis
  ↓
Detected: redis_cannot_connect
  ↓
Pipeline: docker_compose_up, retry_main_command
  ↓
Start all services (postgres, redis, rabbitmq)
  ↓
Retry npm run dev
  ↓
Success!
```

---

## Python + Django + PostgreSQL

### Scenario

Django application with PostgreSQL database.

### Error Patterns

```conf
# Django database errors
django_db_connection_error|OperationalError.*server closed the connection unexpectedly|external_service|docker_compose_up,retry_main_command

django_postgres_unavailable|psycopg2.OperationalError.*FATAL|external_service|docker_compose_up,postgres_health_check,retry_main_command

# Django migration errors
django_migration_error|No such table|file_system|print_logs

django_missing_migrations|No migrations to apply|config|print_logs
```

### Docker Setup

```yaml
# docker-compose.yml
version: '3.8'

services:
  postgres:
    image: postgres:15
    environment:
      POSTGRES_USER: django_user
      POSTGRES_PASSWORD: django_pass
      POSTGRES_DB: django_db
    ports:
      - "5432:5432"
    volumes:
      - postgres_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U django_user"]
      interval: 5s
      timeout: 5s
      retries: 5

volumes:
  postgres_data:
```

### Usage

```bash
# Run migrations with auto-healing
./project-supervisor.sh python manage.py migrate

# Run dev server with auto-healing
./project-supervisor.sh python manage.py runserver

# Via Makefile
make run-supervised-python
```

---

## Adding Custom Patterns

### Step 1: Identify Your Error

Run your command and capture the error message:

```bash
$ make dev
Error: Service connection failed: service-xyz (error: timeout after 5s)
exit status 1
```

### Step 2: Create a Regex Pattern

Extract the key elements:

```
Error: Service connection failed: service-xyz (error: timeout after 5s)
         ^^^^^^^^^^^^^^^^^^^^^^^  ^^^^^^^^^^   ^^^^^^^^^^^^^^^^^^^^^^^^^
         action                   service     details
```

Pattern:
```regex
Service connection failed: (\S+) \(error: (.*)\)
```

Test it:
```bash
$ echo "Service connection failed: service-xyz (error: timeout after 5s)" | \
  grep -E "Service connection failed: (\S+) \(error: (.*)\)"
# Should match!
```

### Step 3: Create a Solution Function

```bash
# In project-supervisor.sh
restart_custom_service() {
    log_info "Restarting custom service..."
    
    if docker restart service-xyz; then
        log_success "Service restarted"
        sleep 2
        return 0
    else
        log_error "Service restart failed"
        return 1
    fi
}
```

Update `execute_solution()`:
```bash
"restart_custom_service")
    restart_custom_service
    ;;
```

### Step 4: Add to Error Patterns

```conf
# In error-patterns.conf
custom_service_timeout|Service connection failed: .* \(error: .*\)|external_service|restart_custom_service,retry_main_command
```

### Step 5: Test

```bash
./project-supervisor.sh make dev
```

---

## Complex Example: Multi-Stage Remediation

### Scenario

Need to handle cascading failures:
1. Service 1 won't start because Service 2 isn't ready
2. Service 2 won't start because it needs initialization
3. Service 3 fails silently if others aren't ready first

### Solution

Define explicit dependency handling:

```conf
# Services must start in order
service_1_init_error|Service 1: waiting for Service 2|config|docker_compose_up,service_2_health_check,service_1_restart,retry_main_command

service_2_init_error|Service 2: initialization failed|config|service_2_initialize,docker_compose_up,retry_main_command

service_3_connection_error|Service 3: connection timeout|external_service|service_1_health_check,service_2_health_check,service_3_restart,retry_main_command
```

Implementation:

```bash
service_1_restart() {
    log_info "Restarting Service 1..."
    docker-compose restart service-1
    sleep 3
    return 0
}

service_2_initialize() {
    log_info "Initializing Service 2..."
    docker-compose exec -T service-2 /init.sh
    sleep 2
    return 0
}

service_2_health_check() {
    log_info "Checking Service 2 health..."
    for i in {1..10}; do
        if docker-compose exec -T service-2 /healthcheck.sh &>/dev/null; then
            log_success "Service 2 is healthy"
            return 0
        fi
        sleep 1
    done
    return 1
}

service_1_health_check() {
    log_info "Checking Service 1 health..."
    docker-compose exec -T service-1 curl localhost:8080/health &>/dev/null
    return $?
}

service_3_restart() {
    log_info "Restarting Service 3..."
    docker-compose restart service-3
    sleep 2
    return 0
}
```

---

## Testing Your Patterns

### Create a Test Script

```bash
#!/bin/bash
# test-patterns.sh

test_pattern() {
    local pattern=$1
    local error_message=$2
    
    echo "Testing: $pattern"
    echo "Message: $error_message"
    
    if echo "$error_message" | grep -qE "$pattern"; then
        echo "✓ MATCH"
    else
        echo "✗ NO MATCH"
    fi
    echo ""
}

# Test cases
test_pattern "failed to connect to.*postgres.*FATAL" \
    "failed to connect to \`host=localhost user=postgres database=postgres\`: server error (FATAL: the database system is starting up (SQLSTATE 57P03))"

test_pattern "Error.*Redis.*connection refused" \
    "Error: Connection to Redis at localhost:6379 refused"

test_pattern "Cannot connect to the Docker daemon" \
    "Cannot connect to the Docker daemon at unix:///var/run/docker.sock"

# Run with:
# bash test-patterns.sh
```

---

## Debugging Remediation

### Enable Detailed Logging

Edit `project-supervisor.sh`:

```bash
# Add at the start of functions
debug_log() {
    if [[ "$DEBUG" == "1" ]]; then
        log_info "[DEBUG] $*"
    fi
}
```

Run with:
```bash
DEBUG=1 ./project-supervisor.sh make dev
```

### Trace Execution

```bash
bash -x ./project-supervisor.sh make dev 2>&1 | tee debug.log
```

### Check Pattern File Syntax

```bash
# Validate error-patterns.conf
while IFS='|' read -r name pattern category pipeline; do
    if [[ ! "$name" =~ ^#.*$ ]] && [[ ! -z "$name" ]]; then
        echo "Pattern: $name"
        echo "  Regex: $pattern"
        echo "  Category: $category"
        echo "  Pipeline: $pipeline"
    fi
done < error-patterns.conf
```

---

## Best Practices

1. **Keep patterns specific** - Avoid false positives
2. **Test regex before adding** - Use `grep -E` to validate
3. **Order patterns by frequency** - More common errors first
4. **Provide clear logs** - Include service names, IPs, ports
5. **Health checks first** - Verify service is ready before retrying
6. **Avoid infinite loops** - Set max retry stages (default: 5)
7. **Document decisions** - Comment why each pattern exists
8. **Version control** - Track pattern changes in git
9. **Monitor costs** - Some remediation may incur cloud costs
10. **Test failures** - What happens if remediation can't help?
