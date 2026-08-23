<?php

// Configuration
$SCRIPT_DIR = __DIR__ . '/..';
$CONFIG_FILE = "$SCRIPT_DIR/error-patterns.conf";
$LOG_DIR = "$SCRIPT_DIR/.supervisor-logs";
$LOG_FILE = "$LOG_DIR/supervisor-" . time() . ".log";
$MAX_REMEDIATION_STAGES = 5;

// Colors
const RED = "\033[0;31m";
const GREEN = "\033[0;32m";
const YELLOW = "\033[1;33m";
const BLUE = "\033[0;34m";
const NC = "\033[0m";

// Global state
$DETECTED_ERROR = "";
$DETECTED_PATTERN = "";
$REMEDIATION_STAGE = 0;
$MAIN_COMMAND = "";

function setup() {
    global $LOG_DIR, $LOG_FILE;
    if (!is_dir($LOG_DIR)) {
        mkdir($LOG_DIR, 0755, true);
    }
    log_info("Healme initialized");
    log_info("Logs: $LOG_FILE");
}

function write_log($msg) {
    global $LOG_FILE;
    $date = date('Y-m-d H:i:s');
    $line = "[$date] $msg\n";
    file_put_contents($LOG_FILE, $line, FILE_APPEND);
}

function log_info($msg) {
    echo BLUE . "[INFO]" . NC . " $msg\n";
    write_log("[INFO] $msg");
}

function log_success($msg) {
    echo GREEN . "[✓]" . NC . " $msg\n";
    write_log("[SUCCESS] $msg");
}

function log_error($msg) {
    echo RED . "[✗]" . NC . " $msg\n";
    write_log("[ERROR] $msg");
}

function log_warning($msg) {
    echo YELLOW . "[!]" . NC . " $msg\n";
    write_log("[WARNING] $msg");
}

function load_error_patterns() {
    global $CONFIG_FILE;
    if (!file_exists($CONFIG_FILE)) {
        log_error("Error patterns config not found: $CONFIG_FILE");
        return [];
    }
    $lines = file($CONFIG_FILE, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES);
    $patterns = [];
    foreach ($lines as $line) {
        $line = trim($line);
        if (empty($line) || str_starts_with($line, '#')) continue;
        $parts = explode('|', $line);
        if (count($parts) >= 4) {
            $patterns[] = [
                'name' => $parts[0],
                'regex' => $parts[1],
                'category' => $parts[2],
                'pipeline' => $parts[3]
            ];
        }
    }
    log_info("Loaded " . count($patterns) . " error patterns from $CONFIG_FILE");
    return $patterns;
}

function detect_error($output, $patterns) {
    global $DETECTED_ERROR, $DETECTED_PATTERN, $REMEDIATION_STAGE;
    foreach ($patterns as $pattern) {
        $regex = '/' . str_replace('/', '\/', $pattern['regex']) . '/';
        // Suppress warnings for invalid regexes that might come from the bash format
        if (@preg_match($regex, $output, $matches)) {
            $DETECTED_ERROR = $pattern['name'];
            $DETECTED_PATTERN = $pattern['regex'];
            $REMEDIATION_STAGE = 0;
            
            log_warning("Error detected: {$pattern['name']} (Category: {$pattern['category']})");
            log_info("Pattern match: " . $matches[0]);
            
            execute_remediation_pipeline($pattern['name'], $pattern['pipeline'], $output);
            return true;
        }
    }
    return false;
}

function execute_remediation_pipeline($error_name, $pipeline, $output) {
    global $REMEDIATION_STAGE, $MAX_REMEDIATION_STAGES;
    log_info("Starting remediation pipeline: $pipeline");
    
    $steps = explode(',', $pipeline);
    foreach ($steps as $step) {
        $step = trim($step);
        $REMEDIATION_STAGE++;
        
        if ($REMEDIATION_STAGE > $MAX_REMEDIATION_STAGES) {
            log_error("Max remediation stages reached ($MAX_REMEDIATION_STAGES)");
            return false;
        }
        
        log_info("Remediation Stage $REMEDIATION_STAGE: $step");
        
        if (execute_solution($step, $error_name)) {
            log_success("Stage $REMEDIATION_STAGE succeeded");
        } else {
            log_warning("Stage $REMEDIATION_STAGE failed, attempting next step");
        }
    }
}

function execute_solution($solution_name, $error_context) {
    switch ($solution_name) {
        case "auto_language_command_remediation": return auto_language_command_remediation($error_context);
        case "start_docker_desktop": return start_docker_desktop();
        case "start_docker_daemon": return start_docker_daemon();
        case "docker_compose_up": return docker_compose_up();
        case "retry_main_command": return retry_main_command();
        case "postgres_health_check": return postgres_health_check();
        case "print_logs": return print_service_logs();
        default:
            log_error("Unknown solution: $solution_name");
            return false;
    }
}

function auto_language_command_remediation($output) {
    global $MAIN_COMMAND;
    log_info("Attempting generic language/tool command remediation...");

    $baseCmd = basename(explode(' ', trim($MAIN_COMMAND))[0]);
    $knownTools = array_filter([
        $baseCmd, "zig", "go", "cargo", "npm", "yarn", "pnpm", "bun", "deno",
        "composer", "pip", "poetry", "mix", "flutter", "git", "docker", "make", "dotnet", "rake"
    ]);

    $lines = explode("\n", $output);
    foreach ($lines as $line) {
        $line = trim($line);
        if (empty($line)) continue;

        foreach ($knownTools as $tool) {
            $candidates = [];

            if (preg_match_all("/['\"](" . preg_quote($tool, '/') . "[ '\"a-zA-Z0-9_.-]+)['\"]/", $line, $qMatches)) {
                foreach ($qMatches[1] as $qm) {
                    $candidates[] = trim($qm);
                }
            }

            if (preg_match("/\b" . preg_quote($tool, '/') . "\b([^\.\;\!\:\,\'\"]+)/", $line, $uMatches)) {
                $candidates[] = $tool . " " . trim($uMatches[1]);
            }

            foreach ($candidates as $cand) {
                $words = preg_split('/\s+/', $cand, -1, PREG_SPLIT_NO_EMPTY);
                if (count($words) <= 1 || $words[0] !== $tool) continue;

                $currentArgs = [];
                for ($i = 1; $i < count($words); $i++) {
                    $word = trim($words[$i], ".,;:!?'\"()");
                    if (empty($word)) continue;
                    $currentArgs[] = $word;

                    $tryCmdStr = $words[0] . " " . implode(" ", $currentArgs);
                    log_info("Executing generic remediation attempt: $tryCmdStr");

                    exec($tryCmdStr . " 2>&1", $cmdOut, $cmdRet);
                    if ($cmdRet === 0) {
                        log_success("Generic remediation command succeeded: $tryCmdStr");
                        return true;
                    }
                    log_warning("Command failed: $tryCmdStr, attempting with next word...");
                }
            }
        }
    }

    log_error("No generic remediation command succeeded");
    return false;
}

function start_docker_desktop() {
    log_info("Attempting to start Docker Desktop...");
    if (PHP_OS_FAMILY === 'Darwin') {
        exec("open -a Docker");
        sleep(3);
        for ($i = 1; $i <= 30; $i++) {
            exec("docker info > /dev/null 2>&1", $out, $ret);
            if ($ret === 0) {
                log_success("Docker Desktop started and ready");
                return true;
            }
            sleep(1);
        }
    } elseif (PHP_OS_FAMILY === 'Linux') {
        exec("sudo systemctl start docker > /dev/null 2>&1", $out, $ret);
        sleep(2);
        exec("docker info > /dev/null 2>&1", $out, $ret);
        if ($ret === 0) {
            log_success("Docker daemon started and ready");
            return true;
        }
    } elseif (PHP_OS_FAMILY === 'Windows') {
        exec("wsl docker info > NUL 2>&1", $out, $ret);
        if ($ret === 0) return true;
    }
    log_error("Failed to start Docker");
    return false;
}

function start_docker_daemon() {
    log_info("Attempting to start Docker daemon...");
    exec("sudo dockerd > /dev/null 2>&1 &", $out, $ret);
    sleep(2);
    exec("docker info > /dev/null 2>&1", $out, $ret);
    if ($ret === 0) {
        log_success("Docker daemon started");
        return true;
    }
    return false;
}

function docker_compose_up() {
    log_info("Running docker-compose up -d...");
    
    // Check if docker-compose exists
    exec("docker-compose --version > /dev/null 2>&1", $out, $ret);
    if ($ret !== 0) {
        log_error("docker-compose not found");
        return false;
    }
    
    if (!file_exists("docker-compose.yml") && !file_exists("docker-compose.yaml")) {
        log_warning("docker-compose.yml not found in current directory");
        $compose_file = shell_exec("find . -maxdepth 3 -name 'docker-compose.y*ml' -print -quit");
        $compose_file = trim($compose_file ?? '');
        if (empty($compose_file)) {
            log_error("Could not find docker-compose file");
            return false;
        }
        log_info("Found docker-compose at: $compose_file");
        chdir(dirname($compose_file));
    }
    
    exec("docker-compose up -d", $out, $ret);
    if ($ret === 0) {
        log_success("docker-compose up completed successfully");
        sleep(5);
        if (postgres_health_check()) {
            log_success("PostgreSQL is ready");
            return true;
        } else {
            log_warning("PostgreSQL not ready yet, but docker-compose succeeded");
            return true;
        }
    } else {
        log_error("docker-compose up failed");
        return false;
    }
}

function postgres_health_check() {
    log_info("Checking PostgreSQL health...");
    $max_attempts = 10;
    for ($attempt = 1; $attempt <= $max_attempts; $attempt++) {
        exec("docker-compose exec -T postgres pg_isready -U postgres > /dev/null 2>&1", $out, $ret);
        if ($ret === 0) {
            log_success("PostgreSQL is ready");
            return true;
        }
        log_info("Waiting for PostgreSQL... (attempt $attempt/$max_attempts)");
        sleep(2);
    }
    log_warning("PostgreSQL health check timeout");
    return false;
}

function retry_main_command() {
    global $MAIN_COMMAND;
    log_info("Retrying main command: $MAIN_COMMAND");
    sleep(2);
    exec($MAIN_COMMAND . " > /dev/null 2>&1", $out, $ret);
    if ($ret === 0) {
        log_success("Main command succeeded after remediation");
        return true;
    } else {
        log_error("Main command still failing");
        return false;
    }
}

function print_service_logs() {
    log_info("Printing service logs...");
    exec("docker-compose --version > /dev/null 2>&1", $out, $ret);
    if ($ret === 0) {
        log_info("=== Docker Compose Logs ===");
        system("docker-compose logs --tail=50 2>/dev/null");
    }
    return true;
}

function execute_command($args, $patterns) {
    global $MAIN_COMMAND;
    $MAIN_COMMAND = implode(" ", $args);
    log_info("Executing: $MAIN_COMMAND");
    
    $descriptorspec = [
        0 => ["pipe", "r"],
        1 => ["pipe", "w"],
        2 => ["pipe", "w"]
    ];
    
    $process = proc_open($MAIN_COMMAND, $descriptorspec, $pipes);
    if (!is_resource($process)) {
        log_error("Failed to spawn command");
        return 1;
    }
    
    stream_set_blocking($pipes[1], false);
    stream_set_blocking($pipes[2], false);
    
    $buffer1 = "";
    $buffer2 = "";
    
    while (true) {
        $read = [$pipes[1], $pipes[2]];
        $write = null;
        $except = null;
        
        $num_changed = stream_select($read, $write, $except, 1);
        if ($num_changed === false) break;
        
        if (in_array($pipes[1], $read)) {
            $data = fread($pipes[1], 8192);
            if ($data) {
                echo $data;
                $buffer1 .= $data;
                while (($pos = strpos($buffer1, "\n")) !== false) {
                    $line = substr($buffer1, 0, $pos);
                    $buffer1 = substr($buffer1, $pos + 1);
                    if (detect_error($line, $patterns)) {
                        log_info("Error remediation in progress...");
                    }
                }
            }
        }
        
        if (in_array($pipes[2], $read)) {
            $data = fread($pipes[2], 8192);
            if ($data) {
                echo $data;
                $buffer2 .= $data;
                while (($pos = strpos($buffer2, "\n")) !== false) {
                    $line = substr($buffer2, 0, $pos);
                    $buffer2 = substr($buffer2, $pos + 1);
                    if (detect_error($line, $patterns)) {
                        log_info("Error remediation in progress...");
                    }
                }
            }
        }
        
        $status = proc_get_status($process);
        if (!$status['running'] && feof($pipes[1]) && feof($pipes[2])) {
            // Process any remaining buffer content
            if (!empty($buffer1)) detect_error($buffer1, $patterns);
            if (!empty($buffer2)) detect_error($buffer2, $patterns);
            break;
        }
    }
    
    fclose($pipes[0]);
    fclose($pipes[1]);
    fclose($pipes[2]);
    $exit_code = proc_close($process);
    
    // Windows workaround for proc_close returning -1 sometimes
    if ($exit_code === -1 && PHP_OS_FAMILY === 'Windows') {
        $exit_code = $status['exitcode'];
    }
    return $exit_code;
}

function main($argv) {
    if (count($argv) < 2) {
        echo "Usage: php {$argv[0]} <command> [args...]\n";
        echo "Example: php {$argv[0]} make dev\n";
        echo "Example: php {$argv[0]} npm run dev\n";
        exit(1);
    }
    
    $args = array_slice($argv, 1);
    
    setup();
    $patterns = load_error_patterns();
    
    log_info("Starting Healme (PHP)");
    log_info("Command: " . implode(" ", $args));
    echo "\n";
    
    $exit_code = execute_command($args, $patterns);
    if ($exit_code === 0) {
        log_success("Command completed successfully");
        exit(0);
    } else {
        log_error("Command failed with exit code: $exit_code");
        exit($exit_code);
    }
}

main($argv);
