use regex::Regex;
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{self, BufRead, BufReader, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const MAX_REMEDIATION_STAGES: usize = 5;

// Colors
const RED: &str = "\x1b[0;31m";
const GREEN: &str = "\x1b[0;32m";
const YELLOW: &str = "\x1b[1;33m";
const BLUE: &str = "\x1b[0;34m";
const NC: &str = "\x1b[0m";

#[derive(Clone)]
struct ErrorPattern {
    name: String,
    regex: Regex,
    category: String,
    pipeline: String,
}

struct AppState {
    log_file: PathBuf,
    patterns: Vec<ErrorPattern>,
    main_command: Vec<String>,
}

fn current_timestamp() -> String {
    let now = SystemTime::now();
    let duration = now.duration_since(UNIX_EPOCH).unwrap_or(Duration::default());
    let secs = duration.as_secs();
    
    format!("{}", secs)
}

fn write_log(log_file: &PathBuf, msg: &str) {
    if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(log_file) {
        let _ = writeln!(file, "[{}] {}", current_timestamp(), msg);
    }
}

fn log_info(log_file: &PathBuf, msg: &str) {
    println!("{}[INFO]{} {}", BLUE, NC, msg);
    write_log(log_file, &format!("[INFO] {}", msg));
}

fn log_success(log_file: &PathBuf, msg: &str) {
    println!("{}[✓]{} {}", GREEN, NC, msg);
    write_log(log_file, &format!("[SUCCESS] {}", msg));
}

fn log_error(log_file: &PathBuf, msg: &str) {
    println!("{}[✗]{} {}", RED, NC, msg);
    write_log(log_file, &format!("[ERROR] {}", msg));
}

fn log_warning(log_file: &PathBuf, msg: &str) {
    println!("{}[!]{} {}", YELLOW, NC, msg);
    write_log(log_file, &format!("[WARNING] {}", msg));
}

fn load_error_patterns(log_file: &PathBuf) -> Vec<ErrorPattern> {
    let config_path = Path::new("..").join("error-patterns.conf");
    let mut patterns = Vec::new();

    if let Ok(file) = fs::File::open(&config_path) {
        let reader = BufReader::new(file);
        for line in reader.lines().filter_map(|l| l.ok()) {
            let trimmed = line.trim();
            if trimmed.is_empty() || trimmed.starts_with('#') {
                continue;
            }
            let parts: Vec<&str> = trimmed.split('|').collect();
            if parts.len() >= 4 {
                if let Ok(re) = Regex::new(parts[1]) {
                    patterns.push(ErrorPattern {
                        name: parts[0].to_string(),
                        regex: re,
                        category: parts[2].to_string(),
                        pipeline: parts[3].to_string(),
                    });
                }
            }
        }
        log_info(log_file, &format!("Loaded {} error patterns from {}", patterns.len(), config_path.display()));
    } else {
        log_error(log_file, &format!("Error patterns config not found: {}", config_path.display()));
    }
    
    patterns
}

fn execute_solution(solution_name: &str, log_file: &PathBuf, main_cmd: &[String]) -> bool {
    match solution_name {
        "auto_language_command_remediation" => auto_language_command_remediation(log_file, main_cmd),
        "start_docker_desktop" => start_docker_desktop(log_file),
        "start_docker_daemon" => start_docker_daemon(log_file),
        "docker_compose_up" => docker_compose_up(log_file),
        "retry_main_command" => retry_main_command(log_file, main_cmd),
        "postgres_health_check" => postgres_health_check(log_file),
        "print_logs" => print_service_logs(log_file),
        _ => {
            log_error(log_file, &format!("Unknown solution: {}", solution_name));
            false
        }
    }
}

fn auto_language_command_remediation(log_file: &PathBuf, main_cmd: &[String]) -> bool {
    log_info(log_file, "Attempting generic language/tool command remediation...");

    let mut known_tools = vec![
        "zig", "go", "cargo", "npm", "yarn", "pnpm", "bun", "deno",
        "composer", "pip", "poetry", "mix", "flutter", "git", "docker", "make", "dotnet", "rake",
    ];

    let base_cmd = Path::new(&main_cmd[0])
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("");
    if !base_cmd.is_empty() && !known_tools.contains(&base_cmd) {
        known_tools.insert(0, base_cmd);
    }

    if let Ok(file) = fs::File::open(log_file) {
        let reader = BufReader::new(file);
        let lines: Vec<String> = reader.lines().filter_map(|l| l.ok()).collect();

        for line in lines {
            for tool in &known_tools {
                let mut candidates = Vec::new();

                let quoted_pattern = format!(r#"['"]({}[ '"a-zA-Z0-9_.-]+)['"]"#, regex::escape(tool));
                if let Ok(re_q) = Regex::new(&quoted_pattern) {
                    for cap in re_q.captures_iter(&line) {
                        if let Some(m) = cap.get(1) {
                            candidates.push(m.as_str().trim().to_string());
                        }
                    }
                }

                let unquoted_pattern = format!(r#"\b{}\b([^\.\;\!\:\,\'\"]+)"#, regex::escape(tool));
                if let Ok(re_u) = Regex::new(&unquoted_pattern) {
                    if let Some(cap) = re_u.captures(&line) {
                        if let Some(m) = cap.get(1) {
                            candidates.push(format!("{} {}", tool, m.as_str().trim()));
                        }
                    }
                }

                for cand in candidates {
                    let words: Vec<&str> = cand.split_whitespace().collect();
                    if words.len() <= 1 || words[0] != *tool {
                        continue;
                    }

                    let mut current_args = Vec::new();
                    for i in 1..words.len() {
                        let word = words[i].trim_matches(|c: char| c.is_ascii_punctuation() && c != '-' && c != '_');
                        if word.is_empty() {
                            continue;
                        }
                        current_args.push(word);

                        let try_cmd_str = format!("{} {}", words[0], current_args.join(" "));
                        log_info(log_file, &format!("Executing generic remediation attempt: {}", try_cmd_str));

                        let mut cmd = Command::new(words[0]);
                        cmd.args(&current_args);

                        if cmd.status().map(|s| s.success()).unwrap_or(false) {
                            log_success(log_file, &format!("Generic remediation command succeeded: {}", try_cmd_str));
                            return true;
                        }
                        log_warning(log_file, &format!("Command failed: {}, attempting with next word...", try_cmd_str));
                    }
                }
            }
        }
    }

    log_error(log_file, "No generic remediation command succeeded");
    false
}

fn start_docker_desktop(log_file: &PathBuf) -> bool {
    log_info(log_file, "Attempting to start Docker Desktop...");
    
    if cfg!(target_os = "macos") {
        let _ = Command::new("open").arg("-a").arg("Docker").status();
        thread::sleep(Duration::from_secs(3));
        for _ in 0..30 {
            if Command::new("docker").arg("info").stdout(Stdio::null()).stderr(Stdio::null()).status().map(|s| s.success()).unwrap_or(false) {
                log_success(log_file, "Docker Desktop started and ready");
                return true;
            }
            thread::sleep(Duration::from_secs(1));
        }
    } else if cfg!(target_os = "linux") {
        let _ = Command::new("sudo").args(&["systemctl", "start", "docker"]).status();
        thread::sleep(Duration::from_secs(2));
        if Command::new("docker").arg("info").stdout(Stdio::null()).stderr(Stdio::null()).status().map(|s| s.success()).unwrap_or(false) {
            log_success(log_file, "Docker daemon started and ready");
            return true;
        }
    } else if cfg!(target_os = "windows") {
        let _ = Command::new("wsl").args(&["docker", "info"]).stdout(Stdio::null()).stderr(Stdio::null()).status();
        return true; 
    }
    log_error(log_file, "Failed to start Docker");
    false
}

fn start_docker_daemon(log_file: &PathBuf) -> bool {
    log_info(log_file, "Attempting to start Docker daemon...");
    let _ = Command::new("sudo").arg("dockerd").spawn();
    thread::sleep(Duration::from_secs(2));
    if Command::new("docker").arg("info").stdout(Stdio::null()).stderr(Stdio::null()).status().map(|s| s.success()).unwrap_or(false) {
        log_success(log_file, "Docker daemon started");
        return true;
    }
    false
}

fn docker_compose_up(log_file: &PathBuf) -> bool {
    log_info(log_file, "Running docker-compose up -d...");
    
    if Command::new("docker-compose").arg("--version").stdout(Stdio::null()).stderr(Stdio::null()).status().is_err() {
        log_error(log_file, "docker-compose not found");
        return false;
    }
    
    if !Path::new("docker-compose.yml").exists() && !Path::new("docker-compose.yaml").exists() {
        log_warning(log_file, "docker-compose.yml not found in current directory");
    }
    
    if Command::new("docker-compose").args(&["up", "-d"]).status().map(|s| s.success()).unwrap_or(false) {
        log_success(log_file, "docker-compose up completed successfully");
        thread::sleep(Duration::from_secs(5));
        if postgres_health_check(log_file) {
            log_success(log_file, "PostgreSQL is ready");
        } else {
            log_warning(log_file, "PostgreSQL not ready yet, but docker-compose succeeded");
        }
        return true;
    } else {
        log_error(log_file, "docker-compose up failed");
        return false;
    }
}

fn postgres_health_check(log_file: &PathBuf) -> bool {
    log_info(log_file, "Checking PostgreSQL health...");
    let max_attempts = 10;
    
    for attempt in 1..=max_attempts {
        if Command::new("docker-compose")
            .args(&["exec", "-T", "postgres", "pg_isready", "-U", "postgres"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .map(|s| s.success())
            .unwrap_or(false) {
            log_success(log_file, "PostgreSQL is ready");
            return true;
        }
        log_info(log_file, &format!("Waiting for PostgreSQL... (attempt {}/{})", attempt, max_attempts));
        thread::sleep(Duration::from_secs(2));
    }
    log_warning(log_file, "PostgreSQL health check timeout");
    false
}

fn retry_main_command(log_file: &PathBuf, main_cmd: &[String]) -> bool {
    log_info(log_file, &format!("Retrying main command: {}", main_cmd.join(" ")));
    thread::sleep(Duration::from_secs(2));
    
    let mut cmd = Command::new(&main_cmd[0]);
    if main_cmd.len() > 1 {
        cmd.args(&main_cmd[1..]);
    }
    
    if cmd.status().map(|s| s.success()).unwrap_or(false) {
        log_success(log_file, "Main command succeeded after remediation");
        true
    } else {
        log_error(log_file, "Main command still failing");
        false
    }
}

fn print_service_logs(log_file: &PathBuf) -> bool {
    log_info(log_file, "Printing service logs...");
    let _ = Command::new("docker-compose").args(&["logs", "--tail=50"]).status();
    true
}

fn execute_remediation_pipeline(pattern: &ErrorPattern, app: &AppState) {
    let mut stage = 0;
    log_info(&app.log_file, &format!("Starting remediation pipeline: {}", pattern.pipeline));
    
    for step in pattern.pipeline.split(',') {
        let step = step.trim();
        if step.is_empty() { continue; }
        
        stage += 1;
        if stage > MAX_REMEDIATION_STAGES {
            log_error(&app.log_file, &format!("Max remediation stages reached ({})", MAX_REMEDIATION_STAGES));
            break;
        }
        
        log_info(&app.log_file, &format!("Remediation Stage {}: {}", stage, step));
        
        if execute_solution(step, &app.log_file, &app.main_command) {
            log_success(&app.log_file, &format!("Stage {} succeeded", stage));
        } else {
            log_warning(&app.log_file, &format!("Stage {} failed, attempting next step", stage));
        }
    }
}

fn process_line(line: &str, app: &AppState) {
    for pattern in &app.patterns {
        if pattern.regex.is_match(line) {
            log_warning(&app.log_file, &format!("Error detected: {} (Category: {})", pattern.name, pattern.category));
            if let Some(mat) = pattern.regex.find(line) {
                log_info(&app.log_file, &format!("Pattern match: {}", mat.as_str()));
            }
            log_info(&app.log_file, "Error remediation in progress...");
            execute_remediation_pipeline(pattern, app);
            break;
        }
    }
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        println!("Usage: {} <command> [args...]", args[0]);
        println!("Example: {} make dev", args[0]);
        std::process::exit(1);
    }
    
    let main_command = args[1..].to_vec();
    
    let log_dir = Path::new("..").join(".supervisor-logs");
    let _ = fs::create_dir_all(&log_dir);
    
    let epoch = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_secs();
    let log_file = log_dir.join(format!("supervisor-{}.log", epoch));
    
    log_info(&log_file, "Healme (Rust) initialized");
    log_info(&log_file, &format!("Logs: {}", log_file.display()));
    
    let patterns = load_error_patterns(&log_file);
    
    let app = Arc::new(AppState {
        log_file: log_file.clone(),
        patterns,
        main_command: main_command.clone(),
    });
    
    log_info(&log_file, &format!("Executing: {}", main_command.join(" ")));
    
    let mut cmd = Command::new(&main_command[0]);
    if main_command.len() > 1 {
        cmd.args(&main_command[1..]);
    }
    
    let mut child = match cmd.stdout(Stdio::piped()).stderr(Stdio::piped()).spawn() {
        Ok(c) => c,
        Err(e) => {
            log_error(&log_file, &format!("Failed to execute command: {}", e));
            std::process::exit(1);
        }
    };
    
    let stdout = child.stdout.take().unwrap();
    let stderr = child.stderr.take().unwrap();
    
    let app_out = Arc::clone(&app);
    let app_err = Arc::clone(&app);
    
    let out_thread = thread::spawn(move || {
        let reader = BufReader::new(stdout);
        for line in reader.lines().filter_map(|l| l.ok()) {
            println!("{}", line);
            process_line(&line, &app_out);
        }
    });
    
    let err_thread = thread::spawn(move || {
        let reader = BufReader::new(stderr);
        for line in reader.lines().filter_map(|l| l.ok()) {
            eprintln!("{}", line);
            process_line(&line, &app_err);
        }
    });
    
    let status = child.wait().unwrap();
    let _ = out_thread.join();
    let _ = err_thread.join();
    
    if status.success() {
        log_success(&log_file, "Command completed successfully");
        std::process::exit(0);
    } else {
        let code = status.code().unwrap_or(1);
        log_error(&log_file, &format!("Command failed with exit code: {}", code));
        std::process::exit(code);
    }
}
