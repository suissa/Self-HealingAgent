package main

import (
	"bufio"
	"fmt"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"sync"
	"syscall"
	"time"
)

// ─── Colors ──────────────────────────────────────────────────────────────────

const (
	colorRed    = "\033[0;31m"
	colorGreen  = "\033[0;32m"
	colorYellow = "\033[1;33m"
	colorBlue   = "\033[0;34m"
	colorReset  = "\033[0m"
)

// ─── Error Pattern ──────────────────────────────────────────────────────────

type ErrorPattern struct {
	Name               string
	Regex              *regexp.Regexp
	RawRegex           string
	Category           string
	RemediationPipeline []string
}

// ─── Supervisor ─────────────────────────────────────────────────────────────

type Supervisor struct {
	scriptDir          string
	configFile         string
	logDir             string
	logFile            string
	tempOutput         string
	patterns           []ErrorPattern
	mainCommand        string
	mainArgs           []string
	maxStages          int
	remediationSuccess bool
	capturedOutput     []string
	logWriter          *os.File
	mu                 sync.Mutex
}

func NewSupervisor() (*Supervisor, error) {
	execPath, err := os.Executable()
	if err != nil {
		// Fallback to working directory
		execPath, _ = os.Getwd()
	} else {
		execPath = filepath.Dir(execPath)
	}

	// Try to find config relative to executable, then CWD
	scriptDir := execPath
	configFile := filepath.Join(scriptDir, "error-patterns.conf")
	if _, err := os.Stat(configFile); os.IsNotExist(err) {
		cwd, _ := os.Getwd()
		configFile = filepath.Join(cwd, "error-patterns.conf")
		if _, err := os.Stat(configFile); err == nil {
			scriptDir = cwd
		}
	}

	logDir := filepath.Join(scriptDir, ".supervisor-logs")
	if err := os.MkdirAll(logDir, 0755); err != nil {
		return nil, fmt.Errorf("failed to create log directory: %w", err)
	}

	logFile := filepath.Join(logDir, fmt.Sprintf("supervisor-%d.log", time.Now().Unix()))

	return &Supervisor{
		scriptDir:  scriptDir,
		configFile: configFile,
		logDir:     logDir,
		logFile:    logFile,
		tempOutput: filepath.Join(os.TempDir(), fmt.Sprintf("supervisor-%d-output.log", os.Getpid())),
		maxStages:  5,
	}, nil
}

// ─── Logging ────────────────────────────────────────────────────────────────

func (s *Supervisor) openLog() error {
	f, err := os.OpenFile(s.logFile, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0644)
	if err != nil {
		return err
	}
	s.logWriter = f
	return nil
}

func (s *Supervisor) writeLog(msg string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	ts := time.Now().Format("2006-01-02 15:04:05")
	line := fmt.Sprintf("[%s] %s\n", ts, msg)
	if s.logWriter != nil {
		s.logWriter.WriteString(line)
	}
}

func (s *Supervisor) logInfo(format string, args ...interface{}) {
	msg := fmt.Sprintf(format, args...)
	fmt.Fprintf(os.Stderr, "%s[INFO]%s %s\n", colorBlue, colorReset, msg)
	s.writeLog("[INFO] " + msg)
}

func (s *Supervisor) logSuccess(format string, args ...interface{}) {
	msg := fmt.Sprintf(format, args...)
	fmt.Fprintf(os.Stderr, "%s[✓]%s %s\n", colorGreen, colorReset, msg)
	s.writeLog("[✓] " + msg)
}

func (s *Supervisor) logError(format string, args ...interface{}) {
	msg := fmt.Sprintf(format, args...)
	fmt.Fprintf(os.Stderr, "%s[✗]%s %s\n", colorRed, colorReset, msg)
	s.writeLog("[✗] " + msg)
}

func (s *Supervisor) logWarning(format string, args ...interface{}) {
	msg := fmt.Sprintf(format, args...)
	fmt.Fprintf(os.Stderr, "%s[!]%s %s\n", colorYellow, colorReset, msg)
	s.writeLog("[!] " + msg)
}

// ─── Config Loading ─────────────────────────────────────────────────────────

func (s *Supervisor) loadErrorPatterns() error {
	f, err := os.Open(s.configFile)
	if err != nil {
		return fmt.Errorf("error patterns config not found: %s", s.configFile)
	}
	defer f.Close()

	scanner := bufio.NewScanner(f)
	lineNum := 0
	for scanner.Scan() {
		lineNum++
		line := strings.TrimSpace(scanner.Text())

		// Skip comments and empty lines
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}

		parts := strings.SplitN(line, "|", 4)
		if len(parts) < 4 {
			s.logWarning("Skipping malformed pattern at line %d: %s", lineNum, line)
			continue
		}

		name := strings.TrimSpace(parts[0])
		rawRegex := strings.TrimSpace(parts[1])
		category := strings.TrimSpace(parts[2])
		pipeline := strings.TrimSpace(parts[3])

		re, err := regexp.Compile(rawRegex)
		if err != nil {
			s.logWarning("Invalid regex at line %d (%s): %v", lineNum, name, err)
			continue
		}

		steps := strings.Split(pipeline, ",")
		for i, step := range steps {
			steps[i] = strings.TrimSpace(step)
		}

		s.patterns = append(s.patterns, ErrorPattern{
			Name:               name,
			Regex:              re,
			RawRegex:           rawRegex,
			Category:           category,
			RemediationPipeline: steps,
		})
	}

	s.logInfo("Loaded %d error patterns from %s", len(s.patterns), s.configFile)
	return scanner.Err()
}

// ─── Error Detection ────────────────────────────────────────────────────────

func (s *Supervisor) detectError(line string) *ErrorPattern {
	for i := range s.patterns {
		if s.patterns[i].Regex.MatchString(line) {
			return &s.patterns[i]
		}
	}
	return nil
}

// ─── Remediation ────────────────────────────────────────────────────────────

func (s *Supervisor) executeRemediationPipeline(pattern *ErrorPattern) {
	s.logInfo("Starting remediation pipeline for: %s", pattern.Name)

	for stage, step := range pattern.RemediationPipeline {
		if stage >= s.maxStages {
			s.logError("Max remediation stages reached (%d)", s.maxStages)
			return
		}

		s.logInfo("Remediation Stage %d: %s", stage+1, step)

		if s.executeSolution(step) {
			s.logSuccess("Stage %d succeeded", stage+1)
		} else {
			s.logWarning("Stage %d failed, attempting next step", stage+1)
		}
	}
}

func (s *Supervisor) executeSolution(name string) bool {
	switch name {
	case "auto_language_command_remediation":
		return s.autoLanguageCommandRemediation()
	case "start_docker_desktop":
		return s.startDockerDesktop()
	case "start_docker_daemon":
		return s.startDockerDaemon()
	case "docker_compose_up":
		return s.dockerComposeUp()
	case "retry_main_command":
		return s.retryMainCommand()
	case "postgres_health_check":
		return s.postgresHealthCheck()
	case "print_logs":
		return s.printServiceLogs()
	default:
		s.logError("Unknown solution: %s", name)
		return false
	}
}

// ─── Solution Implementations ───────────────────────────────────────────────

func (s *Supervisor) autoLanguageCommandRemediation() bool {
	s.logInfo("Attempting generic language/tool command remediation...")

	s.mu.Lock()
	lines := append([]string(nil), s.capturedOutput...)
	s.mu.Unlock()

	if len(lines) == 0 {
		f, err := os.Open(s.tempOutput)
		if err == nil {
			scanner := bufio.NewScanner(f)
			for scanner.Scan() {
				lines = append(lines, scanner.Text())
			}
			f.Close()
		}
	}

	if len(lines) == 0 {
		s.logError("No output log found for remediation")
		return false
	}

	baseCmd := filepath.Base(s.mainCommand)
	knownTools := []string{
		baseCmd, "zig", "go", "cargo", "npm", "yarn", "pnpm", "bun", "deno",
		"composer", "pip", "poetry", "mix", "flutter", "git", "docker", "make", "dotnet", "rake",
	}

	for _, rawLine := range lines {
		line := strings.TrimSpace(rawLine)
		if line == "" {
			continue
		}

		for _, tool := range knownTools {
			if tool == "" {
				continue
			}

			var candidates []string

			quotedPattern := fmt.Sprintf(`['"](%s[ '"a-zA-Z0-9_.-]+)['"]`, regexp.QuoteMeta(tool))
			if reQuoted, err := regexp.Compile(quotedPattern); err == nil {
				matches := reQuoted.FindAllStringSubmatch(line, -1)
				for _, m := range matches {
					if len(m) > 1 {
						candidates = append(candidates, strings.TrimSpace(m[1]))
					}
				}
			}

			unquotedPattern := fmt.Sprintf(`\b%s\b([^\.\;\!\:\,\'\"]+)`, regexp.QuoteMeta(tool))
			if reUnquoted, err := regexp.Compile(unquotedPattern); err == nil {
				if m := reUnquoted.FindStringSubmatch(line); len(m) > 1 {
					candidates = append(candidates, tool+" "+strings.TrimSpace(m[1]))
				}
			}

			for _, cand := range candidates {
				words := strings.Fields(cand)
				if len(words) <= 1 || words[0] != tool {
					continue
				}

				var currentArgs []string
				for i := 1; i < len(words); i++ {
					word := strings.Trim(words[i], ".,;:!?'\"()")
					if word == "" {
						continue
					}
					currentArgs = append(currentArgs, word)

					tryCmdStr := fmt.Sprintf("%s %s", words[0], strings.Join(currentArgs, " "))
					s.logInfo("Executing generic remediation attempt: %s", tryCmdStr)

					cmd := exec.Command(words[0], currentArgs...)
					cmd.Stdout = os.Stdout
					cmd.Stderr = os.Stderr

					if err := cmd.Run(); err == nil {
						s.logSuccess("Generic remediation command succeeded: %s", tryCmdStr)
						return true
					}
					s.logWarning("Command failed: %s, attempting with next word...", tryCmdStr)
				}
			}
		}
	}

	s.logError("No generic remediation command succeeded")
	return false
}

func (s *Supervisor) startDockerDesktop() bool {
	s.logInfo("Attempting to start Docker Desktop...")

	switch runtime.GOOS {
	case "darwin":
		exec.Command("open", "-a", "Docker").Run()
	case "linux":
		// Try systemctl first
		if err := exec.Command("sudo", "systemctl", "start", "docker").Run(); err == nil {
			time.Sleep(2 * time.Second)
			if s.dockerReady() {
				s.logSuccess("Docker daemon started and ready")
				return true
			}
		}
	case "windows":
		// Try starting Docker Desktop on Windows
		exec.Command("cmd", "/c", "start", "", "Docker Desktop").Run()
	}

	// Wait for Docker to be ready
	for i := 0; i < 30; i++ {
		if s.dockerReady() {
			s.logSuccess("Docker Desktop started and ready")
			return true
		}
		time.Sleep(1 * time.Second)
	}

	s.logError("Failed to start Docker")
	return false
}

func (s *Supervisor) startDockerDaemon() bool {
	s.logInfo("Attempting to start Docker daemon...")

	cmd := exec.Command("sudo", "dockerd")
	cmd.Start()
	time.Sleep(2 * time.Second)

	if s.dockerReady() {
		s.logSuccess("Docker daemon started")
		return true
	}
	return false
}

func (s *Supervisor) dockerReady() bool {
	return exec.Command("docker", "info").Run() == nil
}

func (s *Supervisor) dockerComposeUp() bool {
	s.logInfo("Running docker-compose up -d...")

	// Try docker compose (v2) first, then docker-compose (v1)
	composeCmd := "docker-compose"
	if err := exec.Command("docker", "compose", "version").Run(); err == nil {
		composeCmd = "docker compose"
	}

	var cmd *exec.Cmd
	if composeCmd == "docker compose" {
		cmd = exec.Command("docker", "compose", "up", "-d")
	} else {
		cmd = exec.Command("docker-compose", "up", "-d")
	}

	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr

	if err := cmd.Run(); err != nil {
		s.logError("docker-compose up failed: %v", err)
		return false
	}

	s.logSuccess("docker-compose up completed successfully")
	time.Sleep(5 * time.Second)
	return true
}

func (s *Supervisor) postgresHealthCheck() bool {
	s.logInfo("Checking PostgreSQL health...")

	for attempt := 1; attempt <= 10; attempt++ {
		cmd := exec.Command("docker-compose", "exec", "-T", "postgres", "pg_isready", "-U", "postgres")
		if cmd.Run() == nil {
			s.logSuccess("PostgreSQL is ready")
			return true
		}
		s.logInfo("Waiting for PostgreSQL... (attempt %d/10)", attempt)
		time.Sleep(2 * time.Second)
	}

	s.logWarning("PostgreSQL health check timeout")
	return false
}

func (s *Supervisor) retryMainCommand() bool {
	s.logInfo("Retrying main command: %s %s", s.mainCommand, strings.Join(s.mainArgs, " "))
	time.Sleep(2 * time.Second)

	cmd := exec.Command(s.mainCommand, s.mainArgs...)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr

	if err := cmd.Run(); err != nil {
		s.logError("Main command still failing: %v", err)
		return false
	}

	s.logSuccess("Main command succeeded after remediation")
	s.remediationSuccess = true
	return true
}

func (s *Supervisor) printServiceLogs() bool {
	s.logInfo("Printing service logs...")

	cmd := exec.Command("docker-compose", "logs", "--tail=50")
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	cmd.Run()
	return true
}

// ─── Command Execution with Monitoring ──────────────────────────────────────

func (s *Supervisor) executeCommand() int {
	s.logInfo("Executing: %s %s", s.mainCommand, strings.Join(s.mainArgs, " "))

	cmd := exec.Command(s.mainCommand, s.mainArgs...)

	// Create pipes for stdout and stderr
	stdoutPipe, err := cmd.StdoutPipe()
	if err != nil {
		s.logError("Failed to create stdout pipe: %v", err)
		return 1
	}

	stderrPipe, err := cmd.StderrPipe()
	if err != nil {
		s.logError("Failed to create stderr pipe: %v", err)
		return 1
	}

	cmd.Stdin = os.Stdin

	if err := cmd.Start(); err != nil {
		s.logError("Failed to start command: %v", err)
		return 1
	}

	// Open temp output file
	tempFile, _ := os.Create(s.tempOutput)

	var wg sync.WaitGroup

	// Monitor function for a pipe
	monitorPipe := func(pipe io.ReadCloser, isStderr bool) {
		defer wg.Done()
		scanner := bufio.NewScanner(pipe)
		// Increase buffer size for long lines
		scanner.Buffer(make([]byte, 0, 64*1024), 1024*1024)

		for scanner.Scan() {
			line := scanner.Text()

			// Print to user (stdout goes to stdout, stderr to stderr)
			if isStderr {
				fmt.Fprintln(os.Stderr, line)
			} else {
				fmt.Println(line)
			}

			// Log to temp file
			if tempFile != nil {
				tempFile.WriteString(line + "\n")
			}

			s.mu.Lock()
			s.capturedOutput = append(s.capturedOutput, line)
			s.mu.Unlock()

			// Check for errors
			if pattern := s.detectError(line); pattern != nil {
				s.logWarning("Error detected: %s (Category: %s)", pattern.Name, pattern.Category)
				match := pattern.Regex.FindString(line)
				s.logInfo("Pattern match: %s", match)
				s.executeRemediationPipeline(pattern)
			}
		}
	}

	wg.Add(2)
	go monitorPipe(stdoutPipe, false)
	go monitorPipe(stderrPipe, true)

	wg.Wait()

	if tempFile != nil {
		tempFile.Close()
	}

	err = cmd.Wait()
	if s.remediationSuccess {
		return 0
	}
	if err != nil {
		if exitErr, ok := err.(*exec.ExitError); ok {
			return exitErr.ExitCode()
		}
		return 1
	}

	return 0
}

// ─── Cleanup ────────────────────────────────────────────────────────────────

func (s *Supervisor) cleanup() {
	os.Remove(s.tempOutput)
	if s.logWriter != nil {
		s.logWriter.Close()
	}
	s.logInfo("Cleanup completed")
}

// ─── Main ───────────────────────────────────────────────────────────────────

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintf(os.Stderr, "Usage: %s <command> [args...]\n", os.Args[0])
		fmt.Fprintf(os.Stderr, "Example: %s make dev\n", os.Args[0])
		fmt.Fprintf(os.Stderr, "Example: %s npm run dev\n", os.Args[0])
		os.Exit(1)
	}

	sup, err := NewSupervisor()
	if err != nil {
		fmt.Fprintf(os.Stderr, "Failed to initialize supervisor: %v\n", err)
		os.Exit(1)
	}

	if err := sup.openLog(); err != nil {
		fmt.Fprintf(os.Stderr, "Warning: could not open log file: %v\n", err)
	}

	// Setup signal handling
	sigChan := make(chan os.Signal, 1)
	signal.Notify(sigChan, syscall.SIGINT, syscall.SIGTERM)
	go func() {
		<-sigChan
		sup.cleanup()
		os.Exit(1)
	}()

	defer sup.cleanup()

	sup.logInfo("Healme initialized (Go)")
	sup.logInfo("Logs: %s", sup.logFile)

	if err := sup.loadErrorPatterns(); err != nil {
		sup.logError("Failed to load error patterns: %v", err)
		os.Exit(1)
	}

	sup.mainCommand = os.Args[1]
	if len(os.Args) > 2 {
		sup.mainArgs = os.Args[2:]
	}

	sup.logInfo("Starting Healme")
	sup.logInfo("Command: %s", strings.Join(os.Args[1:], " "))
	fmt.Fprintln(os.Stderr)

	exitCode := sup.executeCommand()

	if exitCode == 0 {
		sup.logSuccess("Command completed successfully")
	} else {
		sup.logError("Command failed with exit code: %d", exitCode)
	}

	os.Exit(exitCode)
}
