import Foundation

/// 以异步方式运行随 App 打包的 `wuwa` 命令行工具，不阻塞主线程。
struct CLIRunner {
    let executable: URL

    struct Result {
        let status: Int32
        let output: String
    }

    func run(_ arguments: [String]) async -> Result {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            let buffer = OutputBuffer()
            outPipe.fileHandleForReading.readabilityHandler = { handle in
                buffer.appendOut(handle.availableData)
            }
            errPipe.fileHandleForReading.readabilityHandler = { handle in
                buffer.appendErr(handle.availableData)
            }
            process.terminationHandler = { finished in
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                buffer.appendOut(outPipe.fileHandleForReading.readDataToEndOfFile())
                buffer.appendErr(errPipe.fileHandleForReading.readDataToEndOfFile())
                continuation.resume(returning: Result(status: finished.terminationStatus, output: buffer.combined))
            }
            do {
                try process.run()
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(returning: Result(status: -1, output: "启动 wuwa 失败：\(error.localizedDescription)"))
            }
        }
    }
}

private final class OutputBuffer {
    private let lock = NSLock()
    private var out = Data()
    private var err = Data()

    func appendOut(_ chunk: Data) {
        lock.lock()
        out.append(chunk)
        lock.unlock()
    }

    func appendErr(_ chunk: Data) {
        lock.lock()
        err.append(chunk)
        lock.unlock()
    }

    var combined: String {
        lock.lock()
        defer { lock.unlock() }
        let stdout = String(decoding: out, as: UTF8.self)
        let stderr = String(decoding: err, as: UTF8.self)
        if stderr.isEmpty { return stdout }
        return stdout.isEmpty ? stderr : stdout + "\n" + stderr
    }
}
