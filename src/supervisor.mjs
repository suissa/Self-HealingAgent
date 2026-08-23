#!/usr/bin/env node

/**
 * Healme - CLI Agent for Auto-Healing Project Startup Errors
 *
 * Node.js port of healme.sh
 * Monitors terminal output, detects errors semantically, and executes solutions
 * automatically using configurable error patterns and remediation pipelines.
 *
 * Usage:
 *   node src/supervisor.mjs make dev
 *   node src/supervisor.mjs npm run dev
 *   healme make dev  (when installed globally)
 */

import { spawn, execSync } from "node:child_process";
import { createReadStream, mkdirSync, writeFileSync, appendFileSync, unlinkSync, existsSync, readFileSync } from "node:fs";
import { join, dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { createInterface } from "node:readline";
import { platform, pid } from "node:process";
import { tmpdir } from "node:os";

// ─── Constants ──────────────────────────────────────────────────────────────

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);

const COLOR = {
  red: "\x1b[0;31m",
  green: "\x1b[0;32m",
  yellow: "\x1b[1;33m",
  blue: "\x1b[0;34m",
  reset: "\x1b[0m",
};

const MAX_REMEDIATION_STAGES = 5;

// ─── Supervisor ─────────────────────────────────────────────────────────────

class Supervisor {
  constructor() {
    this.scriptDir = this.#findScriptDir();
    this.configFile = join(this.scriptDir, "error-patterns.conf");
    this.logDir = join(this.scriptDir, ".supervisor-logs");
    this.logFile = join(this.logDir, `supervisor-${Math.floor(Date.now() / 1000)}.log`);
    this.tempOutput = join(tmpdir(), `supervisor-${pid}-output.log`);
    this.patterns = [];
    this.mainCommand = "";
    this.mainArgs = [];
    this.remediationSuccess = false;
    this.capturedOutput = [];
  }

  #findScriptDir() {
    // Try parent of src/ first (project root)
    const projectRoot = resolve(__dirname, "..");
    if (existsSync(join(projectRoot, "error-patterns.conf"))) {
      return projectRoot;
    }
    // Fallback to CWD
    if (existsSync(join(process.cwd(), "error-patterns.conf"))) {
      return process.cwd();
    }
    return projectRoot;
  }

  // ─── Logging ────────────────────────────────────────────────────────────

  #writeLog(msg) {
    const ts = new Date().toISOString().replace("T", " ").slice(0, 19);
    const line = `[${ts}] ${msg}\n`;
    try {
      appendFileSync(this.logFile, line);
    } catch {
      // Ignore log write failures
    }
  }

  logInfo(msg) {
    process.stderr.write(`${COLOR.blue}[INFO]${COLOR.reset} ${msg}\n`);
    this.#writeLog(`[INFO] ${msg}`);
  }

  logSuccess(msg) {
    process.stderr.write(`${COLOR.green}[✓]${COLOR.reset} ${msg}\n`);
    this.#writeLog(`[✓] ${msg}`);
  }

  logError(msg) {
    process.stderr.write(`${COLOR.red}[✗]${COLOR.reset} ${msg}\n`);
    this.#writeLog(`[✗] ${msg}`);
  }

  logWarning(msg) {
    process.stderr.write(`${COLOR.yellow}[!]${COLOR.reset} ${msg}\n`);
    this.#writeLog(`[!] ${msg}`);
  }

  // ─── Setup ──────────────────────────────────────────────────────────────

  setup() {
    mkdirSync(this.logDir, { recursive: true });
    // Initialize log file
    writeFileSync(this.logFile, "");
    this.logInfo("Healme initialized (Node.js)");
    this.logInfo(`Logs: ${this.logFile}`);
  }

  cleanup() {
    try {
      unlinkSync(this.tempOutput);
    } catch {
      // Ignore
    }
    this.logInfo("Cleanup completed");
  }

  // ─── Config Loading ────────────────────────────────────────────────────

  loadErrorPatterns() {
    if (!existsSync(this.configFile)) {
      this.logError(`Error patterns config not found: ${this.configFile}`);
      return false;
    }

    const content = readFileSync(this.configFile, "utf-8");
    const lines = content.split("\n");

    for (let i = 0; i < lines.length; i++) {
      const line = lines[i].trim();

      // Skip comments and empty lines
      if (!line || line.startsWith("#")) continue;

      const parts = line.split("|");
      if (parts.length < 4) {
        this.logWarning(`Skipping malformed pattern at line ${i + 1}: ${line}`);
        continue;
      }

      const name = parts[0].trim();
      const rawRegex = parts[1].trim();
      const category = parts[2].trim();
      const pipeline = parts[3].trim();

      let regex;
      try {
        regex = new RegExp(rawRegex);
      } catch (err) {
        this.logWarning(`Invalid regex at line ${i + 1} (${name}): ${err.message}`);
        continue;
      }

      const steps = pipeline.split(",").map((s) => s.trim());

      this.patterns.push({ name, regex, rawRegex, category, steps });
    }

    this.logInfo(`Loaded ${this.patterns.length} error patterns from ${this.configFile}`);
    return true;
  }

  // ─── Error Detection ──────────────────────────────────────────────────

  detectError(line) {
    for (const pattern of this.patterns) {
      if (pattern.regex.test(line)) {
        return pattern;
      }
    }
    return null;
  }

  // ─── Remediation ──────────────────────────────────────────────────────

  executeRemediationPipeline(pattern) {
    this.logInfo(`Starting remediation pipeline for: ${pattern.name}`);

    for (let stage = 0; stage < pattern.steps.length; stage++) {
      if (stage >= MAX_REMEDIATION_STAGES) {
        this.logError(`Max remediation stages reached (${MAX_REMEDIATION_STAGES})`);
        return;
      }

      const step = pattern.steps[stage];
      this.logInfo(`Remediation Stage ${stage + 1}: ${step}`);

      if (this.executeSolution(step)) {
        this.logSuccess(`Stage ${stage + 1} succeeded`);
      } else {
        this.logWarning(`Stage ${stage + 1} failed, attempting next step`);
      }
    }
  }

  executeSolution(name) {
    switch (name) {
      case "auto_language_command_remediation":
        return this.#autoLanguageCommandRemediation();
      case "start_docker_desktop":
        return this.#startDockerDesktop();
      case "start_docker_daemon":
        return this.#startDockerDaemon();
      case "docker_compose_up":
        return this.#dockerComposeUp();
      case "retry_main_command":
        return this.#retryMainCommand();
      case "postgres_health_check":
        return this.#postgresHealthCheck();
      case "print_logs":
        return this.#printServiceLogs();
      default:
        this.logError(`Unknown solution: ${name}`);
        return false;
    }
  }

  // ─── Solution Implementations ─────────────────────────────────────────

  #autoLanguageCommandRemediation() {
    this.logInfo("Attempting generic language/tool command remediation...");

    let lines = this.capturedOutput;
    if ((!lines || lines.length === 0) && existsSync(this.tempOutput)) {
      const content = readFileSync(this.tempOutput, "utf-8");
      lines = content.split("\n");
    }

    if (!lines || lines.length === 0) {
      this.logError("No output log found for remediation");
      return false;
    }

    const baseCmd = (this.mainCommand || "").split("/").pop().split("\\").pop();
    const knownTools = [
      baseCmd, "zig", "go", "cargo", "npm", "yarn", "pnpm", "bun", "deno",
      "composer", "pip", "poetry", "mix", "flutter", "git", "docker", "make", "dotnet", "rake"
    ].filter(Boolean);

    for (const line of lines) {
      if (!line.trim()) continue;

      for (const tool of knownTools) {
        let candidates = [];

        const quotedRegex = new RegExp(`['"](${tool}[ '"a-zA-Z0-9_.-]+)['"]`, "g");
        let qMatch;
        while ((qMatch = quotedRegex.exec(line)) !== null) {
          candidates.push(qMatch[1].trim());
        }

        const unquotedRegex = new RegExp(`\\b${tool}\\b([^\\.\\;\\!\\:\\,\\'\\"]+)`);
        const uMatch = line.match(unquotedRegex);
        if (uMatch) {
          candidates.push(`${tool} ${uMatch[1].trim()}`);
        }

        for (const cand of candidates) {
          const words = cand.split(/\s+/).filter(Boolean);
          if (words.length <= 1 || words[0] !== tool) continue;

          let currentArgs = [];
          for (let i = 1; i < words.length; i++) {
            const word = words[i].replace(/[.,;:!?'"()]/g, "").trim();
            if (!word) continue;
            currentArgs.push(word);

            const tryCmd = `${words[0]} ${currentArgs.join(" ")}`;
            this.logInfo(`Executing generic remediation attempt: ${tryCmd}`);

            if (this.#runSync(words[0], currentArgs, { stdio: "inherit" })) {
              this.logSuccess(`Generic remediation command succeeded: ${tryCmd}`);
              return true;
            } else {
              this.logWarning(`Command failed: ${tryCmd}, attempting with next word...`);
            }
          }
        }
      }
    }

    this.logError("No generic remediation command succeeded");
    return false;
  }

  #runSync(cmd, args = [], opts = {}) {
    try {
      execSync(`${cmd} ${args.join(" ")}`, {
        stdio: opts.stdio || "pipe",
        timeout: opts.timeout || 30000,
        ...opts,
      });
      return true;
    } catch {
      return false;
    }
  }

  #dockerReady() {
    return this.#runSync("docker", ["info"]);
  }

  #startDockerDesktop() {
    this.logInfo("Attempting to start Docker Desktop...");

    const os = platform;
    if (os === "darwin") {
      this.#runSync("open", ["-a", "Docker"]);
    } else if (os === "linux") {
      this.#runSync("sudo", ["systemctl", "start", "docker"]);
    } else if (os === "win32") {
      this.#runSync("cmd", ["/c", "start", '""', '"Docker Desktop"']);
    }

    // Wait for Docker to be ready
    for (let i = 0; i < 30; i++) {
      if (this.#dockerReady()) {
        this.logSuccess("Docker Desktop started and ready");
        return true;
      }
      this.#sleep(1000);
    }

    this.logError("Failed to start Docker");
    return false;
  }

  #startDockerDaemon() {
    this.logInfo("Attempting to start Docker daemon...");
    this.#runSync("sudo", ["dockerd", "&"]);
    this.#sleep(2000);
    if (this.#dockerReady()) {
      this.logSuccess("Docker daemon started");
      return true;
    }
    return false;
  }

  #dockerComposeUp() {
    this.logInfo("Running docker-compose up -d...");

    // Try docker compose v2 first
    let success = this.#runSync("docker", ["compose", "up", "-d"], { stdio: "inherit" });
    if (!success) {
      success = this.#runSync("docker-compose", ["up", "-d"], { stdio: "inherit" });
    }

    if (success) {
      this.logSuccess("docker-compose up completed successfully");
      this.#sleep(5000);
      return true;
    }

    this.logError("docker-compose up failed");
    return false;
  }

  #postgresHealthCheck() {
    this.logInfo("Checking PostgreSQL health...");

    for (let attempt = 1; attempt <= 10; attempt++) {
      if (this.#runSync("docker-compose", ["exec", "-T", "postgres", "pg_isready", "-U", "postgres"])) {
        this.logSuccess("PostgreSQL is ready");
        return true;
      }
      this.logInfo(`Waiting for PostgreSQL... (attempt ${attempt}/10)`);
      this.#sleep(2000);
    }

    this.logWarning("PostgreSQL health check timeout");
    return false;
  }

  #retryMainCommand() {
    this.logInfo(`Retrying main command: ${this.mainCommand} ${this.mainArgs.join(" ")}`);
    this.#sleep(2000);

    if (this.#runSync(this.mainCommand, this.mainArgs, { stdio: "inherit" })) {
      this.logSuccess("Main command succeeded after remediation");
      this.remediationSuccess = true;
      return true;
    }

    this.logError("Main command still failing");
    return false;
  }

  #printServiceLogs() {
    this.logInfo("Printing service logs...");
    this.#runSync("docker-compose", ["logs", "--tail=50"], { stdio: "inherit" });
    return true;
  }

  #sleep(ms) {
    try {
      execSync(platform === "win32" ? `ping -n ${Math.ceil(ms / 1000)} 127.0.0.1 > nul` : `sleep ${ms / 1000}`, { stdio: "pipe" });
    } catch {
      // Ignore
    }
  }

  // ─── Command Execution ────────────────────────────────────────────────

  executeCommand() {
    return new Promise((resolve) => {
      this.logInfo(`Executing: ${this.mainCommand} ${this.mainArgs.join(" ")}`);

      const child = spawn(this.mainCommand, this.mainArgs, {
        stdio: ["inherit", "pipe", "pipe"],
        shell: true,
      });

      let tempLines = [];

      const processLine = (line, isStderr) => {
        // Print to user
        if (isStderr) {
          process.stderr.write(line + "\n");
        } else {
          process.stdout.write(line + "\n");
        }

        tempLines.push(line);
        this.capturedOutput.push(line);

        // Check for errors
        const pattern = this.detectError(line);
        if (pattern) {
          this.logWarning(`Error detected: ${pattern.name} (Category: ${pattern.category})`);
          const match = line.match(pattern.regex);
          if (match) {
            this.logInfo(`Pattern match: ${match[0]}`);
          }
          this.executeRemediationPipeline(pattern);
        }
      };

      if (child.stdout) {
        const rlStdout = createInterface({ input: child.stdout });
        rlStdout.on("line", (line) => processLine(line, false));
      }

      if (child.stderr) {
        const rlStderr = createInterface({ input: child.stderr });
        rlStderr.on("line", (line) => processLine(line, true));
      }

      child.on("close", (code) => {
        // Write temp output
        try {
          writeFileSync(this.tempOutput, tempLines.join("\n"));
        } catch {
          // Ignore
        }
        if (this.remediationSuccess) {
          resolve(0);
        } else {
          resolve(code ?? 1);
        }
      });

      child.on("error", (err) => {
        this.logError(`Failed to start command: ${err.message}`);
        resolve(1);
      });
    });
  }
}

// ─── Entry Point ──────────────────────────────────────────────────────────

async function main() {
  const args = process.argv.slice(2);

  if (args.length === 0) {
    console.error(`Usage: healme <command> [args...]`);
    console.error(`Example: healme make dev`);
    console.error(`Example: healme npm run dev`);
    process.exit(1);
  }

  const sup = new Supervisor();

  // Setup signal handling
  const handleExit = () => {
    sup.cleanup();
    process.exit(1);
  };
  process.on("SIGINT", handleExit);
  process.on("SIGTERM", handleExit);

  sup.setup();

  if (!sup.loadErrorPatterns()) {
    process.exit(1);
  }

  sup.mainCommand = args[0];
  sup.mainArgs = args.slice(1);

  sup.logInfo("Starting Healme");
  sup.logInfo(`Command: ${args.join(" ")}`);
  console.error();

  const exitCode = await sup.executeCommand();

  if (exitCode === 0) {
    sup.logSuccess("Command completed successfully");
  } else {
    sup.logError(`Command failed with exit code: ${exitCode}`);
  }

  sup.cleanup();
  process.exit(exitCode);
}

main();
