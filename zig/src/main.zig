const std = @import("std");

const MAX_REMEDIATION_STAGES: usize = 5;

// Colors
const RED = "\x1b[0;31m";
const GREEN = "\x1b[0;32m";
const YELLOW = "\x1b[1;33m";
const BLUE = "\x1b[0;34m";
const NC = "\x1b[0m";

const ErrorPattern = struct {
    name: []const u8,
    regex: []const u8,
    category: []const u8,
    pipeline: []const u8,
};

fn currentTimestamp() u64 {
    return @as(u64, @intCast(std.time.timestamp()));
}

fn writeLog(log_file: []const u8, msg: []const u8) void {
    var file = std.fs.cwd().openFile(log_file, .{ .mode = .read_write }) catch |err| switch (err) {
        error.FileNotFound => std.fs.cwd().createFile(log_file, .{}) catch return,
        else => return,
    };
    defer file.close();
    
    file.seekFromEnd(0) catch return;
    
    const writer = file.writer();
    writer.print("[{d}] {s}\n", .{currentTimestamp(), msg}) catch return;
}

fn logInfo(log_file: []const u8, msg: []const u8) void {
    std.debug.print("{s}[INFO]{s} {s}\n", .{BLUE, NC, msg});
    var buf: [1024]u8 = undefined;
    const formatted = std.fmt.bufPrint(&buf, "[INFO] {s}", .{msg}) catch return;
    writeLog(log_file, formatted);
}

fn logSuccess(log_file: []const u8, msg: []const u8) void {
    std.debug.print("{s}[✓]{s} {s}\n", .{GREEN, NC, msg});
    var buf: [1024]u8 = undefined;
    const formatted = std.fmt.bufPrint(&buf, "[SUCCESS] {s}", .{msg}) catch return;
    writeLog(log_file, formatted);
}

fn logError(log_file: []const u8, msg: []const u8) void {
    std.debug.print("{s}[✗]{s} {s}\n", .{RED, NC, msg});
    var buf: [1024]u8 = undefined;
    const formatted = std.fmt.bufPrint(&buf, "[ERROR] {s}", .{msg}) catch return;
    writeLog(log_file, formatted);
}

fn logWarning(log_file: []const u8, msg: []const u8) void {
    std.debug.print("{s}[!]{s} {s}\n", .{YELLOW, NC, msg});
    var buf: [1024]u8 = undefined;
    const formatted = std.fmt.bufPrint(&buf, "[WARNING] {s}", .{msg}) catch return;
    writeLog(log_file, formatted);
}

// Simple wildcard match: A.*B.*C
fn matchPattern(pattern: []const u8, text: []const u8) bool {
    var iter = std.mem.splitSequence(u8, pattern, ".*");
    var current_text = text;
    
    while (iter.next()) |part| {
        if (part.len == 0) continue;
        if (std.mem.indexOf(u8, current_text, part)) |idx| {
            current_text = current_text[idx + part.len ..];
        } else {
            return false;
        }
    }
    return true;
}

fn loadErrorPatterns(allocator: std.mem.Allocator, log_file: []const u8) ![]ErrorPattern {
    var patterns = std.ArrayList(ErrorPattern).init(allocator);
    
    const config_path = "../error-patterns.conf";
    const file = std.fs.cwd().openFile(config_path, .{}) catch |err| {
        logError(log_file, "Error patterns config not found");
        return err;
    };
    defer file.close();
    
    var buf_reader = std.io.bufferedReader(file.reader());
    var in_stream = buf_reader.reader();
    
    var buf: [4096]u8 = undefined;
    while (in_stream.readUntilDelimiterOrEof(&buf, '\n') catch null) |line| {
        const trimmed = std.mem.trim(u8, line, " \r\t");
        if (trimmed.len == 0 or trimmed[0] == '#') continue;
        
        var iter = std.mem.splitScalar(u8, trimmed, '|');
        const name = iter.next() orelse continue;
        const regex = iter.next() orelse continue;
        const category = iter.next() orelse continue;
        const pipeline = iter.next() orelse continue;
        
        try patterns.append(.{
            .name = try allocator.dupe(u8, name),
            .regex = try allocator.dupe(u8, regex),
            .category = try allocator.dupe(u8, category),
            .pipeline = try allocator.dupe(u8, pipeline),
        });
    }
    
    var msg_buf: [128]u8 = undefined;
    const msg = std.fmt.bufPrint(&msg_buf, "Loaded {d} error patterns", .{patterns.items.len}) catch "Loaded error patterns";
    logInfo(log_file, msg);
    
    return patterns.toOwnedSlice();
}

fn runCommandSilently(allocator: std.mem.Allocator, argv: []const []const u8) bool {
    var child = std.process.Child.init(argv, allocator);
    child.stdout_behavior = .Ignore;
    child.stderr_behavior = .Ignore;
    
    const term = child.spawnAndWait() catch return false;
    return switch (term) {
        .Exited => |code| code == 0,
        else => false,
    };
}

fn startDockerDesktop(allocator: std.mem.Allocator, log_file: []const u8) bool {
    logInfo(log_file, "Attempting to start Docker Desktop...");
    const builtin = @import("builtin");
    switch (builtin.os.tag) {
        .macos => {
            _ = runCommandSilently(allocator, &[_][]const u8{"open", "-a", "Docker"});
            std.time.sleep(3 * std.time.ns_per_s);
            var i: usize = 0;
            while (i < 30) : (i += 1) {
                if (runCommandSilently(allocator, &[_][]const u8{"docker", "info"})) {
                    logSuccess(log_file, "Docker Desktop started and ready");
                    return true;
                }
                std.time.sleep(1 * std.time.ns_per_s);
            }
        },
        .linux => {
            _ = runCommandSilently(allocator, &[_][]const u8{"sudo", "systemctl", "start", "docker"});
            std.time.sleep(2 * std.time.ns_per_s);
            if (runCommandSilently(allocator, &[_][]const u8{"docker", "info"})) {
                logSuccess(log_file, "Docker daemon started and ready");
                return true;
            }
        },
        .windows => {
            _ = runCommandSilently(allocator, &[_][]const u8{"wsl", "docker", "info"});
            return true;
        },
        else => {},
    }
    
    logError(log_file, "Failed to start Docker");
    return false;
}

fn startDockerDaemon(allocator: std.mem.Allocator, log_file: []const u8) bool {
    logInfo(log_file, "Attempting to start Docker daemon...");
    
    var child = std.process.Child.init(&[_][]const u8{"sudo", "dockerd"}, allocator);
    child.stdout_behavior = .Ignore;
    child.stderr_behavior = .Ignore;
    _ = child.spawn() catch {};
    
    std.time.sleep(2 * std.time.ns_per_s);
    if (runCommandSilently(allocator, &[_][]const u8{"docker", "info"})) {
        logSuccess(log_file, "Docker daemon started");
        return true;
    }
    return false;
}

fn dockerComposeUp(allocator: std.mem.Allocator, log_file: []const u8) bool {
    logInfo(log_file, "Running docker-compose up -d...");
    
    if (!runCommandSilently(allocator, &[_][]const u8{"docker-compose", "--version"})) {
        logError(log_file, "docker-compose not found");
        return false;
    }
    
    if (runCommandSilently(allocator, &[_][]const u8{"docker-compose", "up", "-d"})) {
        logSuccess(log_file, "docker-compose up completed successfully");
        std.time.sleep(5 * std.time.ns_per_s);
        if (postgresHealthCheck(allocator, log_file)) {
            logSuccess(log_file, "PostgreSQL is ready");
        } else {
            logWarning(log_file, "PostgreSQL not ready yet, but docker-compose succeeded");
        }
        return true;
    } else {
        logError(log_file, "docker-compose up failed");
        return false;
    }
}

fn postgresHealthCheck(allocator: std.mem.Allocator, log_file: []const u8) bool {
    logInfo(log_file, "Checking PostgreSQL health...");
    const max_attempts: usize = 10;
    
    var i: usize = 1;
    while (i <= max_attempts) : (i += 1) {
        if (runCommandSilently(allocator, &[_][]const u8{"docker-compose", "exec", "-T", "postgres", "pg_isready", "-U", "postgres"})) {
            logSuccess(log_file, "PostgreSQL is ready");
            return true;
        }
        
        var msg_buf: [128]u8 = undefined;
        const msg = std.fmt.bufPrint(&msg_buf, "Waiting for PostgreSQL... (attempt {d}/{d})", .{i, max_attempts}) catch "";
        logInfo(log_file, msg);
        std.time.sleep(2 * std.time.ns_per_s);
    }
    
    logWarning(log_file, "PostgreSQL health check timeout");
    return false;
}

fn retryMainCommand(allocator: std.mem.Allocator, log_file: []const u8, main_cmd: []const []const u8) bool {
    logInfo(log_file, "Retrying main command...");
    std.time.sleep(2 * std.time.ns_per_s);
    
    if (runCommandSilently(allocator, main_cmd)) {
        logSuccess(log_file, "Main command succeeded after remediation");
        return true;
    } else {
        logError(log_file, "Main command still failing");
        return false;
    }
}

fn printServiceLogs(allocator: std.mem.Allocator, log_file: []const u8) bool {
    logInfo(log_file, "Printing service logs...");
    _ = runCommandSilently(allocator, &[_][]const u8{"docker-compose", "logs", "--tail=50"});
    return true;
}

fn autoLanguageCommandRemediation(allocator: std.mem.Allocator, log_file: []const u8, main_cmd: []const []const u8) bool {
    logInfo(log_file, "Attempting generic language/tool command remediation...");

    var known_tools = std.ArrayList([]const u8).init(allocator);
    defer known_tools.deinit();

    if (main_cmd.len > 0) {
        known_tools.append(main_cmd[0]) catch {};
    }
    const tools_list = [_][]const u8{
        "zig", "go", "cargo", "npm", "yarn", "pnpm", "bun", "deno",
        "composer", "pip", "poetry", "mix", "flutter", "git", "docker", "make", "dotnet", "rake"
    };
    for (tools_list) |t| {
        known_tools.append(t) catch {};
    }

    const file = std.fs.cwd().openFile(log_file, .{}) catch return false;
    defer file.close();

    var buf_reader = std.io.bufferedReader(file.reader());
    var in_stream = buf_reader.reader();
    var line_buf: [4096]u8 = undefined;

    while (in_stream.readUntilDelimiterOrEof(&line_buf, '\n') catch null) |line| {
        for (known_tools.items) |tool| {
            if (std.mem.indexOf(u8, line, tool)) |idx| {
                const rest = line[idx + tool.len ..];
                var words_iter = std.mem.tokenizeAny(u8, rest, " \t'\".,;:!()[]{}");
                var current_args = std.ArrayList([]const u8).init(allocator);
                defer current_args.deinit();

                current_args.append(tool) catch continue;

                while (words_iter.next()) |w| {
                    if (w.len == 0) continue;
                    current_args.append(w) catch break;

                    if (runCommandSilently(allocator, current_args.items)) {
                        logSuccess(log_file, "Generic remediation command succeeded");
                        return true;
                    }
                }
            }
        }
    }

    logError(log_file, "No generic remediation command succeeded");
    return false;
}

fn executeSolution(allocator: std.mem.Allocator, solution_name: []const u8, log_file: []const u8, main_cmd: []const []const u8) bool {
    if (std.mem.eql(u8, solution_name, "auto_language_command_remediation")) {
        return autoLanguageCommandRemediation(allocator, log_file, main_cmd);
    } else if (std.mem.eql(u8, solution_name, "start_docker_desktop")) {
        return startDockerDesktop(allocator, log_file);
    } else if (std.mem.eql(u8, solution_name, "start_docker_daemon")) {
        return startDockerDaemon(allocator, log_file);
    } else if (std.mem.eql(u8, solution_name, "docker_compose_up")) {
        return dockerComposeUp(allocator, log_file);
    } else if (std.mem.eql(u8, solution_name, "retry_main_command")) {
        return retryMainCommand(allocator, log_file, main_cmd);
    } else if (std.mem.eql(u8, solution_name, "postgres_health_check")) {
        return postgresHealthCheck(allocator, log_file);
    } else if (std.mem.eql(u8, solution_name, "print_logs")) {
        return printServiceLogs(allocator, log_file);
    } else {
        var msg_buf: [128]u8 = undefined;
        const msg = std.fmt.bufPrint(&msg_buf, "Unknown solution: {s}", .{solution_name}) catch "";
        logError(log_file, msg);
        return false;
    }
}

fn executeRemediationPipeline(allocator: std.mem.Allocator, pattern: ErrorPattern, log_file: []const u8, main_cmd: []const []const u8) void {
    var stage: usize = 0;
    
    var msg_buf: [256]u8 = undefined;
    const msg = std.fmt.bufPrint(&msg_buf, "Starting remediation pipeline: {s}", .{pattern.pipeline}) catch "";
    logInfo(log_file, msg);
    
    var iter = std.mem.splitScalar(u8, pattern.pipeline, ',');
    while (iter.next()) |step| {
        const trimmed = std.mem.trim(u8, step, " ");
        if (trimmed.len == 0) continue;
        
        stage += 1;
        if (stage > MAX_REMEDIATION_STAGES) {
            logError(log_file, "Max remediation stages reached");
            break;
        }
        
        var smsg_buf: [128]u8 = undefined;
        const smsg = std.fmt.bufPrint(&smsg_buf, "Remediation Stage {d}: {s}", .{stage, trimmed}) catch "";
        logInfo(log_file, smsg);
        
        if (executeSolution(allocator, trimmed, log_file, main_cmd)) {
            var msg2_buf: [128]u8 = undefined;
            const msg2 = std.fmt.bufPrint(&msg2_buf, "Stage {d} succeeded", .{stage}) catch "";
            logSuccess(log_file, msg2);
        } else {
            var msg3_buf: [128]u8 = undefined;
            const msg3 = std.fmt.bufPrint(&msg3_buf, "Stage {d} failed, attempting next step", .{stage}) catch "";
            logWarning(log_file, msg3);
        }
    }
}

fn processLine(allocator: std.mem.Allocator, line: []const u8, patterns: []const ErrorPattern, log_file: []const u8, main_cmd: []const []const u8) void {
    for (patterns) |pattern| {
        if (matchPattern(pattern.regex, line)) {
            var msg_buf: [256]u8 = undefined;
            const msg = std.fmt.bufPrint(&msg_buf, "Error detected: {s} (Category: {s})", .{pattern.name, pattern.category}) catch "";
            logWarning(log_file, msg);
            
            logInfo(log_file, "Error remediation in progress...");
            executeRemediationPipeline(allocator, pattern, log_file, main_cmd);
            break;
        }
    }
}

pub fn main() !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var args_iter = try std.process.argsWithAllocator(allocator);
    defer args_iter.deinit();

    const exe_name = args_iter.next() orelse "";
    
    var main_command = std.ArrayList([]const u8).init(allocator);
    while (args_iter.next()) |arg| {
        try main_command.append(arg);
    }
    
    if (main_command.items.len == 0) {
        std.debug.print("Usage: {s} <command> [args...]\n", .{exe_name});
        std.process.exit(1);
    }

    const log_dir = "../.supervisor-logs";
    std.fs.cwd().makeDir(log_dir) catch |err| switch (err) {
        error.PathAlreadyExists => {},
        else => |e| return e,
    };
    
    var log_file_buf: [128]u8 = undefined;
    const log_file = try std.fmt.bufPrint(&log_file_buf, "../.supervisor-logs/supervisor-{d}.log", .{currentTimestamp()});

    logInfo(log_file, "Healme (Zig) initialized");
    
    const patterns = loadErrorPatterns(allocator, log_file) catch &[_]ErrorPattern{};
    
    logInfo(log_file, "Executing main command...");
    
    var child = std.process.Child.init(main_command.items, allocator);
    child.stdout_behavior = .Pipe;
    child.stderr_behavior = .Pipe;
    
    try child.spawn();
    
    const stdout = child.stdout.?;
    const stderr = child.stderr.?;
    
    var buf_stdout = std.io.bufferedReader(stdout);
    var buf_stderr = std.io.bufferedReader(stderr);
    
    const Poller = struct {
        fn poll(alloc: std.mem.Allocator, reader: anytype, prefix: []const u8, pats: []const ErrorPattern, lf: []const u8, mc: []const []const u8) void {
            _ = prefix;
            var line_buf: [4096]u8 = undefined;
            while (reader.readUntilDelimiterOrEof(&line_buf, '\n') catch null) |line| {
                std.debug.print("{s}\n", .{line});
                processLine(alloc, line, pats, lf, mc);
            }
        }
    };
    
    const thread1 = try std.Thread.spawn(.{}, Poller.poll, .{allocator, buf_stdout.reader(), "STDOUT", patterns, log_file, main_command.items});
    const thread2 = try std.Thread.spawn(.{}, Poller.poll, .{allocator, buf_stderr.reader(), "STDERR", patterns, log_file, main_command.items});
    
    thread1.join();
    thread2.join();
    
    const term = try child.wait();
    if (term == .Exited and term.Exited == 0) {
        logSuccess(log_file, "Command completed successfully");
        std.process.exit(0);
    } else {
        logError(log_file, "Command failed");
        std.process.exit(1);
    }
}
