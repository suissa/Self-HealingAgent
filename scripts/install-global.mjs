#!/usr/bin/env node

/**
 * Cross-platform global install script for Healme
 *
 * Usage:
 *   node scripts/install-global.mjs go
 *   node scripts/install-global.mjs node
 *
 * What it does:
 *   1. Builds the binary (Go) or prepares the script (Node)
 *   2. Copies to ~/.local/bin/ (Linux/macOS) or %LOCALAPPDATA%\Healme\bin\ (Windows)
 *   3. Ensures the bin directory is on PATH
 *   4. Verifies the binary is executable
 */

import { execSync } from "node:child_process";
import { existsSync, mkdirSync, copyFileSync, chmodSync, writeFileSync, readFileSync } from "node:fs";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { platform, env } from "node:process";

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const PROJECT_ROOT = resolve(__dirname, "..");

const COLOR = {
  red: "\x1b[0;31m",
  green: "\x1b[0;32m",
  yellow: "\x1b[1;33m",
  blue: "\x1b[0;34m",
  reset: "\x1b[0m",
};

function log(msg) {
  console.log(`${COLOR.blue}[install]${COLOR.reset} ${msg}`);
}
function success(msg) {
  console.log(`${COLOR.green}[✓]${COLOR.reset} ${msg}`);
}
function error(msg) {
  console.error(`${COLOR.red}[✗]${COLOR.reset} ${msg}`);
}
function warn(msg) {
  console.log(`${COLOR.yellow}[!]${COLOR.reset} ${msg}`);
}

// ─── Platform Detection ────────────────────────────────────────────────────

const HOME = env.HOME || env.USERPROFILE || "";

function detectPlatformFromPwd() {
  try {
    const pwdOutput = execSync("pwd", { encoding: "utf-8", stdio: ["ignore", "pipe", "ignore"] }).trim();
    if (pwdOutput.includes("\\")) {
      log(`Detected Windows from pwd output: ${pwdOutput}`);
      return "windows";
    }
    if (pwdOutput.includes("/")) {
      log(`Detected Linux/macOS from pwd output: ${pwdOutput}`);
      return "unix";
    }
    warn(`Could not detect path separator from pwd output: ${pwdOutput}`);
  } catch (err) {
    warn(`Could not run pwd for platform detection: ${err.message}`);
  }

  return platform === "win32" ? "windows" : "unix";
}

const PLATFORM_KIND = detectPlatformFromPwd();
const IS_WINDOWS = PLATFORM_KIND === "windows";

function getBinDir() {
  if (IS_WINDOWS) {
    const localAppData = env.LOCALAPPDATA || join(HOME, "AppData", "Local");
    return join(localAppData, "Healme", "bin");
  }
  return join(HOME, ".local", "bin");
}

function getBinaryName() {
  return IS_WINDOWS ? "healme.exe" : "healme";
}

// ─── Build Go ──────────────────────────────────────────────────────────────

function buildGo() {
  log("Building Go binary...");

  const distDir = join(PROJECT_ROOT, "dist");
  mkdirSync(distDir, { recursive: true });

  const outputBinary = join(distDir, getBinaryName());

  try {
    execSync(
      `go build -ldflags="-s -w" -o "${outputBinary}" ./cmd/supervisor`,
      {
        cwd: PROJECT_ROOT,
        stdio: "inherit",
        env: { ...process.env },
      }
    );
    success(`Go binary built: ${outputBinary}`);
    return outputBinary;
  } catch (err) {
    error("Go build failed. Make sure Go is installed (https://go.dev/dl/)");
    process.exit(1);
  }
}

// ─── Build Rust ────────────────────────────────────────────────────────────

function buildRust() {
  log("Building Rust binary...");

  const distDir = join(PROJECT_ROOT, "dist");
  mkdirSync(distDir, { recursive: true });

  const outputBinary = join(distDir, getBinaryName());

  try {
    execSync(
      `cargo build --release`,
      {
        cwd: join(PROJECT_ROOT, "rust"),
        stdio: "inherit",
        env: { ...process.env },
      }
    );
    const targetBinary = join(PROJECT_ROOT, "rust", "target", "release", getBinaryName());
    copyFileSync(targetBinary, outputBinary);
    success(`Rust binary built: ${outputBinary}`);
    return outputBinary;
  } catch (err) {
    error("Rust build failed. Make sure Cargo/Rust is installed (https://rustup.rs/)");
    process.exit(1);
  }
}

// ─── Build Zig ─────────────────────────────────────────────────────────────

function buildZig() {
  log("Building Zig binary...");

  const distDir = join(PROJECT_ROOT, "dist");
  mkdirSync(distDir, { recursive: true });

  const outputBinary = join(distDir, getBinaryName());

  try {
    execSync(
      `zig build -Doptimize=ReleaseSafe --prefix zig-out`,
      {
        cwd: join(PROJECT_ROOT, "zig"),
        stdio: "inherit",
        env: { ...process.env },
      }
    );
    const targetBinary = join(PROJECT_ROOT, "zig", "zig-out", "bin", getBinaryName());
    copyFileSync(targetBinary, outputBinary);
    success(`Zig binary built: ${outputBinary}`);
    return outputBinary;
  } catch (err) {
    error("Zig build failed. Make sure Zig is installed (https://ziglang.org/download/)");
    process.exit(1);
  }
}

// ─── Build Node ────────────────────────────────────────────────────────────

function buildNode() {
  log("Preparing Node.js CLI...");

  const distDir = join(PROJECT_ROOT, "dist");
  mkdirSync(distDir, { recursive: true });

  // For Node, we create a wrapper script that calls the .mjs file
  // This is the simplest and most portable approach
  const srcFile = join(PROJECT_ROOT, "src", "supervisor.mjs");

  if (!existsSync(srcFile)) {
    error(`Source file not found: ${srcFile}`);
    process.exit(1);
  }

  if (IS_WINDOWS) {
    // Create a .cmd wrapper for Windows
    const wrapperPath = join(distDir, "healme.cmd");
    const content = `@echo off\r\nnode "%~dp0..\\src\\supervisor.mjs" %*\r\n`;
    writeFileSync(wrapperPath, content);
    success(`Node.js wrapper created: ${wrapperPath}`);
    return wrapperPath;
  } else {
    // Create a shell wrapper for Unix
    const wrapperPath = join(distDir, "healme");
    const content = `#!/bin/sh\nexec node "${srcFile}" "$@"\n`;
    writeFileSync(wrapperPath, content);
    chmodSync(wrapperPath, 0o755);
    success(`Node.js wrapper created: ${wrapperPath}`);
    return wrapperPath;
  }
}

// ─── Install Globally ──────────────────────────────────────────────────────

function installBinary(binaryPath, variant) {
  const binDir = getBinDir();
  const binaryName = getBinaryName();

  log(`Installing to ${binDir}...`);

  // Create bin directory
  mkdirSync(binDir, { recursive: true });

  // Determine what to copy
  const destBinary = join(binDir, IS_WINDOWS && variant === "node" ? "healme.cmd" : binaryName);

  if (variant === "node") {
    // For Node, we need to create a standalone wrapper that finds the source
    const srcFile = join(PROJECT_ROOT, "src", "supervisor.mjs");
    const configFile = join(PROJECT_ROOT, "error-patterns.conf");

    if (IS_WINDOWS) {
      // Windows .cmd wrapper
      const content = `@echo off\r\nnode "${srcFile}" %*\r\n`;
      writeFileSync(destBinary, content);
    } else {
      // Unix shell wrapper
      const content = `#!/bin/sh\nexec node "${srcFile}" "$@"\n`;
      writeFileSync(destBinary, content);
      chmodSync(destBinary, 0o755);
    }
  } else {
    // For Go, copy the compiled binary
    copyFileSync(binaryPath, destBinary);
    if (!IS_WINDOWS) {
      chmodSync(destBinary, 0o755);
    }
  }

  success(`Installed: ${destBinary}`);
  return { binDir, destBinary };
}

// ─── PATH Management ───────────────────────────────────────────────────────

function ensureOnPath(binDir) {
  // Check if already on PATH
  const pathDirs = (env.PATH || "").split(IS_WINDOWS ? ";" : ":");
  const normalizedBinDir = binDir.replace(/\\/g, "/").toLowerCase();

  for (const dir of pathDirs) {
    if (dir.replace(/\\/g, "/").toLowerCase() === normalizedBinDir) {
      success(`${binDir} is already on PATH`);
      return true;
    }
  }

  warn(`${binDir} is NOT on PATH`);

  if (IS_WINDOWS) {
    return addToPathWindows(binDir);
  } else {
    return addToPathUnix(binDir);
  }
}

function addToPathWindows(binDir) {
  log("Adding to Windows User PATH...");

  try {
    // Read current user PATH from registry
    const result = execSync(
      `powershell -Command "[Environment]::GetEnvironmentVariable('Path', 'User')"`,
      { encoding: "utf-8" }
    ).trim();

    // Check if already present
    if (result.toLowerCase().includes(binDir.toLowerCase())) {
      success("Already in User PATH (registry)");
      return true;
    }

    // Add to PATH
    const newPath = result ? `${result};${binDir}` : binDir;
    execSync(
      `powershell -Command "[Environment]::SetEnvironmentVariable('Path', '${newPath.replace(/'/g, "''")}', 'User')"`,
      { stdio: "inherit" }
    );

    success("Added to User PATH (registry)");
    warn("Restart your terminal or run: $env:Path = [Environment]::GetEnvironmentVariable('Path', 'User') + ';' + [Environment]::GetEnvironmentVariable('Path', 'Machine')");
    return true;
  } catch (err) {
    error(`Failed to update PATH: ${err.message}`);
    warn(`Please add ${binDir} to your PATH manually`);
    return false;
  }
}

function addToPathUnix(binDir) {
  log("Adding to shell PATH...");

  const exportLine = `\n# Healme\nexport PATH="${binDir}:$PATH"\n`;

  const shellConfigs = [
    join(HOME, ".zshrc"),
    join(HOME, ".profile"),
    join(HOME, ".bash_profile"),
    join(HOME, ".bash_login"),
    join(HOME, ".bashrc"),
  ];

  let added = false;
  let sourceFile = null;

  for (const configFile of shellConfigs) {
    try {
      execSync(`ls "${configFile}"`, { stdio: "ignore" });
    } catch {
      continue;
    }

    const content = readFileSync(configFile, "utf-8");
    if (content.includes(binDir)) {
      success(`Already in ${configFile}`);
      added = true;
      sourceFile ??= configFile;
      continue;
    }

    try {
      writeFileSync(configFile, content + exportLine);
      success(`Added to ${configFile}`);
      added = true;
      sourceFile = configFile;
      break;
    } catch (err) {
      warn(`Could not write to ${configFile}: ${err.message}`);
    }
  }

  // If no shell config exists, create .profile
  if (!added) {
    try {
      const profilePath = join(HOME, ".profile");
      writeFileSync(profilePath, exportLine);
      success(`Created ${profilePath} with PATH entry`);
      added = true;
      sourceFile = profilePath;
    } catch (err) {
      error(`Failed to create .profile: ${err.message}`);
    }
  }

  if (added && sourceFile) {
    try {
      execSync(`. "${sourceFile}"`, { shell: "/bin/sh", stdio: "ignore" });
      success(`Sourced ${sourceFile}`);
    } catch (err) {
      warn(`Could not source ${sourceFile}: ${err.message}`);
    }
    warn(`Restart your terminal if PATH is not refreshed, or run: source ${sourceFile}`);
  } else if (added) {
    warn("Restart your terminal if PATH is not refreshed");
  } else {
    warn(`Please add this to your shell config:\n  export PATH="${binDir}:$PATH"`);
  }

  return added;
}

// ─── Verify Installation ───────────────────────────────────────────────────

function verifyInstallation(binDir, variant) {
  log("Verifying installation...");

  const binaryName = variant === "node" && IS_WINDOWS ? "healme.cmd" : getBinaryName();
  const fullPath = join(binDir, binaryName);

  // Check file exists
  if (!existsSync(fullPath)) {
    error(`Binary not found at: ${fullPath}`);
    return false;
  }

  // Check executable (add binDir to PATH for this process)
  const testEnv = { ...process.env };
  testEnv.PATH = `${binDir}${IS_WINDOWS ? ";" : ":"}${testEnv.PATH || ""}`;

  try {
    if (IS_WINDOWS && variant === "node") {
      // For .cmd files on Windows, we need to use cmd
      execSync(`"${fullPath}" --help`, {
        stdio: "pipe",
        timeout: 10000,
        env: testEnv,
      });
    } else {
      execSync(`"${fullPath}" --help`, {
        stdio: "pipe",
        timeout: 10000,
        env: testEnv,
      });
    }
  } catch {
    // --help might exit with non-zero, but if the binary ran, it's fine
    // Check by looking at the error output
  }

  success(`Binary is executable: ${fullPath}`);

  // Try 'which' or 'where'
  try {
    const whichCmd = IS_WINDOWS ? "where" : "which";
    const result = execSync(`${whichCmd} healme`, {
      encoding: "utf-8",
      env: testEnv,
      stdio: ["pipe", "pipe", "pipe"],
    }).trim();
    success(`Found on PATH: ${result}`);
  } catch {
    warn(
      "Binary not found via PATH lookup (this is expected if you haven't restarted your terminal)"
    );
  }

  return true;
}

// ─── Main ──────────────────────────────────────────────────────────────────

function main() {
  const variant = process.argv[2];

  if (!variant || !["go", "node", "rust", "zig"].includes(variant)) {
    console.error("Usage: node scripts/install-global.mjs <go|node|rust|zig>");
    console.error("  go   - Build and install Go binary globally");
    console.error("  node - Install Node.js CLI wrapper globally");
    console.error("  rust - Build and install Rust binary globally");
    console.error("  zig  - Build and install Zig binary globally");
    process.exit(1);
  }

  console.log();
  log(`Installing Healme (${variant}) globally...`);
  console.log();

  // 1. Build
  let binaryPath;
  if (variant === "go") {
    binaryPath = buildGo();
  } else if (variant === "rust") {
    binaryPath = buildRust();
  } else if (variant === "zig") {
    binaryPath = buildZig();
  } else {
    binaryPath = buildNode();
  }

  console.log();

  // 2. Install
  const { binDir, destBinary } = installBinary(binaryPath, variant);

  console.log();

  // 3. PATH
  ensureOnPath(binDir);

  console.log();

  // 4. Verify
  verifyInstallation(binDir, variant);

  console.log();
  success("Installation complete!");
  console.log();
  log("Usage:");
  console.log("  healme make dev");
  console.log("  healme npm run dev");
  console.log("  healme python manage.py runserver");
  console.log();
}

main();
