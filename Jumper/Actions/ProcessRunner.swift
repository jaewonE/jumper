import Foundation
import Darwin

/// How a child process ended.
struct ProcessResult: Equatable {
    enum Ending: Equatable {
        case exited(Int32)
        case signaled(Int32)
        case timedOut
        case cancelled
        case outputLimit
        case launchFailed(String)
    }

    var ending: Ending
    var stdout: String
    var stderr: String

    var succeeded: Bool { ending == .exited(0) }
}

extension ProcessResult.Ending {
    /// Whether a newly generated script failing with this ending should be retried once with AI.
    var isRetryableRuntimeError: Bool {
        switch self {
        case .exited(let code): return code != 0
        case .signaled, .timedOut, .outputLimit: return true
        case .cancelled, .launchFailed: return false
        }
    }
}

/// Runs a program in its own process group, so a timeout or Esc ends the
/// whole tree it started. Arguments go to the program as they are: nothing
/// is put together as a shell string.
final class ProcessRunner: @unchecked Sendable {
    struct Request {
        var executable: String
        var arguments: [String] = []
        var workingDirectory: String?
        var environment: [String: String] = ProcessRunner.defaultEnvironment()
        var timeout: TimeInterval = 30
        var outputLimit: Int = 1 << 20
        /// Scheduled background runs use longer poll intervals (250 ms) and `.utility` QoS.
        var background: Bool = false
    }

    private let lock = NSLock()
    private var cancelRequested = false
    private let uptime: () -> TimeInterval

    /// Monotonic uptime excluding system sleep (`CLOCK_UPTIME_RAW`).
    static func systemUptime() -> TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000
    }

    init(uptime: @escaping () -> TimeInterval = ProcessRunner.systemUptime) {
        self.uptime = uptime
    }

    /// Asks a running `run` to stop. Safe from any thread.
    func cancel() {
        lock.lock(); cancelRequested = true; lock.unlock()
    }

    private var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelRequested
    }

    static func defaultEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ExecutableSearch.augmentedPATH(env["PATH"])
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        env["LC_CTYPE"] = env["LC_CTYPE"] ?? "UTF-8"
        env["PYTHONIOENCODING"] = "utf-8"
        // Never hand down variables that only make sense inside Xcode.
        for key in env.keys where key.hasPrefix("DYLD_") || key.hasPrefix("__XPC_") || key == "OS_ACTIVITY_DT_MODE" {
            env[key] = nil
        }
        return env
    }

    /// Blocks until the process and the pipes it holds are done.
    func runSync(_ request: Request) -> ProcessResult {
        var outPipe: [Int32] = [-1, -1]
        var errPipe: [Int32] = [-1, -1]
        guard pipe(&outPipe) == 0, pipe(&errPipe) == 0 else {
            return ProcessResult(ending: .launchFailed(String(cString: strerror(errno))), stdout: "", stderr: "")
        }
        let devNull = open("/dev/null", O_RDONLY)

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, devNull, 0)
        posix_spawn_file_actions_adddup2(&actions, outPipe[1], 1)
        posix_spawn_file_actions_adddup2(&actions, errPipe[1], 2)
        for fd in [outPipe[0], outPipe[1], errPipe[0], errPipe[1], devNull] {
            posix_spawn_file_actions_addclose(&actions, fd)
        }
        if let cwd = request.workingDirectory {
            posix_spawn_file_actions_addchdir_np(&actions, cwd)
        }

        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        // A group of its own, so killpg reaches every descendant, and the
        // default signal handlers back.
        var flags = Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK)
        flags |= Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)
        posix_spawnattr_setflags(&attr, flags)
        posix_spawnattr_setpgroup(&attr, 0)
        var allSignals = sigset_t()
        sigfillset(&allSignals)
        posix_spawnattr_setsigdefault(&attr, &allSignals)
        var noSignals = sigset_t()
        sigemptyset(&noSignals)
        posix_spawnattr_setsigmask(&attr, &noSignals)

        let argv = [request.executable] + request.arguments
        let envp = request.environment.map { "\($0.key)=\($0.value)" }
        var pid: pid_t = 0
        let spawnError = withCStrings(argv) { cArgv in
            withCStrings(envp) { cEnv in
                posix_spawn(&pid, request.executable, &actions, &attr, cArgv, cEnv)
            }
        }
        close(outPipe[1]); close(errPipe[1]); close(devNull)
        if spawnError != 0 {
            close(outPipe[0]); close(errPipe[0])
            return ProcessResult(ending: .launchFailed(String(cString: strerror(spawnError))), stdout: "", stderr: "")
        }

        for fd in [outPipe[0], errPipe[0]] {
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        }

        var out = Data(), err = Data()
        var openFDs: [Int32] = [outPipe[0], errPipe[0]]
        let start = uptime()
        var exitStatus: Int32?
        var exitedAt: TimeInterval?
        var forcedEnding: ProcessResult.Ending?
        var buffer = [UInt8](repeating: 0, count: 65536)
        let pollTimeoutMs: Int32 = request.background ? 250 : 20
        let idleSleepUs: useconds_t = request.background ? 250_000 : 10_000

        func killGroup() {
            killpg(pid, SIGTERM)
            kill(pid, SIGTERM)
            let deadline = uptime() + 1
            while uptime() < deadline {
                var status: Int32 = 0
                if waitpid(pid, &status, WNOHANG) == pid { exitStatus = status; break }
                usleep(20_000)
            }
            killpg(pid, SIGKILL)
            kill(pid, SIGKILL)
        }

        while true {
            if exitStatus == nil {
                var status: Int32 = 0
                if waitpid(pid, &status, WNOHANG) == pid {
                    exitStatus = status
                    exitedAt = uptime()
                }
            }
            if forcedEnding == nil {
                if isCancelled { forcedEnding = .cancelled }
                else if uptime() - start > request.timeout { forcedEnding = .timedOut }
                else if out.count + err.count > request.outputLimit { forcedEnding = .outputLimit }
                if forcedEnding != nil { killGroup() }
            }
            // Pipes left open by something the script put in the background
            // do not hold up the result for long.
            if openFDs.isEmpty { if exitStatus != nil { break } }
            if let exitedAt, uptime() - exitedAt > 0.3 { break }
            if forcedEnding != nil, exitStatus != nil { break }

            if openFDs.isEmpty {
                usleep(idleSleepUs)
                continue
            }
            var pfds = openFDs.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
            _ = poll(&pfds, nfds_t(pfds.count), pollTimeoutMs)
            for p in pfds where p.revents != 0 {
                let n = read(p.fd, &buffer, buffer.count)
                if n > 0 {
                    if p.fd == outPipe[0] { out.append(buffer, count: n) } else { err.append(buffer, count: n) }
                } else if n == 0 || (errno != EAGAIN && errno != EINTR) {
                    close(p.fd)
                    openFDs.removeAll { $0 == p.fd }
                }
            }
        }
        for fd in openFDs { close(fd) }
        if exitStatus == nil {
            var status: Int32 = 0
            waitpid(pid, &status, 0)
            exitStatus = status
        }

        let limit = request.outputLimit
        let stdout = String(decoding: out.prefix(limit), as: UTF8.self)
        let stderr = String(decoding: err.prefix(limit), as: UTF8.self)
        let ending: ProcessResult.Ending
        if let forcedEnding {
            ending = forcedEnding
        } else {
            let s = exitStatus ?? 0
            let signal = s & 0x7f
            ending = signal == 0 ? .exited((s >> 8) & 0xff) : .signaled(signal)
        }
        return ProcessResult(ending: ending, stdout: stdout, stderr: stderr)
    }

    /// Runs on a background thread; the Swift task's cancellation stops it.
    func run(_ request: Request) async -> ProcessResult {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<ProcessResult, Never>) in
                let thread = Thread { cont.resume(returning: self.runSync(request)) }
                thread.qualityOfService = request.background ? .utility : .userInitiated
                thread.start()
            }
        } onCancel: {
            self.cancel()
        }
    }
}

private func withCStrings<R>(_ strings: [String], _ body: (UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> R) -> R {
    var pointers: [UnsafeMutablePointer<CChar>?] = strings.map { strdup($0) }
    pointers.append(nil)
    defer { pointers.forEach { free($0) } }
    return pointers.withUnsafeMutableBufferPointer { body($0.baseAddress!) }
}
