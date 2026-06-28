#!/usr/bin/env node

/**
 * Build script for Node.js version of ProjectSupervisor
 * Creates a wrapper script in dist/ that invokes the supervisor
 */

import { mkdirSync, writeFileSync, chmodSync } from "node:fs";
import { join, dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { platform } from "node:process";

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const PROJECT_ROOT = resolve(__dirname, "..");

const distDir = join(PROJECT_ROOT, "dist");
mkdirSync(distDir, { recursive: true });

const srcFile = join(PROJECT_ROOT, "src", "supervisor.mjs");

if (platform === "win32") {
  const wrapperPath = join(distDir, "project-supervisor.cmd");
  writeFileSync(wrapperPath, `@echo off\r\nnode "${srcFile}" %*\r\n`);
  console.log(`✓ Built: ${wrapperPath}`);
} else {
  const wrapperPath = join(distDir, "project-supervisor");
  writeFileSync(wrapperPath, `#!/bin/sh\nexec node "${srcFile}" "$@"\n`);
  chmodSync(wrapperPath, 0o755);
  console.log(`✓ Built: ${wrapperPath}`);
}

console.log("Build complete: dist/");
