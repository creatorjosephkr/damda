import Foundation
import os

/// Captured output of a subprocess execution.
public struct CommandResult: Sendable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data

    public init(exitCode: Int32, stdout: Data, stderr: Data) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }

    public var stdoutString: String {
        String(data: stdout, encoding: .utf8) ?? ""
    }

    public var stderrString: String {
        String(data: stderr, encoding: .utf8) ?? ""
    }
}

/// Asynchronous subprocess runner with pipe streaming and structured Task cancellation support.
public enum CommandRunner {
    public static func run(
        executableURL: URL,
        arguments: [String],
        environment: [String: String]? = nil,
        onStdoutChunk: (@Sendable (Data) -> Void)? = nil,
        onStderrChunk: (@Sendable (Data) -> Void)? = nil
    ) async throws -> CommandResult {
        try Task.checkCancellation()

        final class State: @unchecked Sendable {
            let lock = OSAllocatedUnfairLock()
            var process: Process?
            var stdoutData = Data()
            var stderrData = Data()
            var wasCancelled = false
            var resumed = false
        }

        let state = State()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let process = Process()
                process.executableURL = executableURL
                process.arguments = arguments
                if let environment {
                    process.environment = environment
                }

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let stdoutHandle = stdoutPipe.fileHandleForReading
                let stderrHandle = stderrPipe.fileHandleForReading

                state.lock.withLock {
                    state.process = process
                }

                stdoutHandle.readabilityHandler = { handle in
                    let data = handle.availableData
                    if data.isEmpty {
                        handle.readabilityHandler = nil
                        return
                    }
                    state.lock.withLock {
                        state.stdoutData.append(data)
                    }
                    onStdoutChunk?(data)
                }

                stderrHandle.readabilityHandler = { handle in
                    let data = handle.availableData
                    if data.isEmpty {
                        handle.readabilityHandler = nil
                        return
                    }
                    state.lock.withLock {
                        state.stderrData.append(data)
                    }
                    onStderrChunk?(data)
                }

                process.terminationHandler = { terminatedProcess in
                    stdoutHandle.readabilityHandler = nil
                    stderrHandle.readabilityHandler = nil

                    let remainingStdout = stdoutHandle.readDataToEndOfFile()
                    let remainingStderr = stderrHandle.readDataToEndOfFile()

                    let (finalStdout, finalStderr, cancelled, shouldResume): (Data, Data, Bool, Bool) = state.lock.withLock {
                        if !remainingStdout.isEmpty {
                            state.stdoutData.append(remainingStdout)
                        }
                        if !remainingStderr.isEmpty {
                            state.stderrData.append(remainingStderr)
                        }
                        if state.resumed {
                            return (Data(), Data(), false, false)
                        }
                        state.resumed = true
                        return (state.stdoutData, state.stderrData, state.wasCancelled, true)
                    }

                    if !remainingStdout.isEmpty {
                        onStdoutChunk?(remainingStdout)
                    }
                    if !remainingStderr.isEmpty {
                        onStderrChunk?(remainingStderr)
                    }

                    guard shouldResume else { return }

                    if cancelled || Task.isCancelled {
                        continuation.resume(throwing: WinUSBError.cancelled)
                    } else {
                        continuation.resume(returning: CommandResult(
                            exitCode: terminatedProcess.terminationStatus,
                            stdout: finalStdout,
                            stderr: finalStderr
                        ))
                    }
                }

                do {
                    try process.run()
                    // Handle cancellation that raced right before process.run()
                    let shouldTerminate = state.lock.withLock {
                        state.wasCancelled || Task.isCancelled
                    }
                    if shouldTerminate && process.isRunning {
                        process.terminate()
                    }
                } catch {
                    stdoutHandle.readabilityHandler = nil
                    stderrHandle.readabilityHandler = nil
                    let shouldResume = state.lock.withLock {
                        if state.resumed { return false }
                        state.resumed = true
                        return true
                    }
                    if shouldResume {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            let runningProcess: Process? = state.lock.withLock {
                state.wasCancelled = true
                return state.process
            }
            if let runningProcess, runningProcess.isRunning {
                runningProcess.terminate()
                let pid = runningProcess.processIdentifier
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) {
                    if runningProcess.isRunning && pid > 0 {
                        kill(pid, SIGKILL)
                    }
                }
            }
        }
    }
}
