import Foundation

struct DownloadRequest {
    let id: UUID
    let url: String
    let format: AudioFormat
    let outputDirectory: URL
    let ytdlpPath: String
    let ffmpegPath: String
    let embedMetadata: Bool
    let embedThumbnail: Bool
    let videoHeight: Int
    let cookiesFile: String
    let cookiesBrowser: String
}

enum DownloadResult {
    case success(String?)
    case failure(String)
    case cancelled
}

final class DownloadTask {
    typealias ProgressHandler = (_ percent: Double, _ speed: String, _ eta: String) -> Void

    private let request: DownloadRequest
    private let onProgress: ProgressHandler
    private let onTitle: (String) -> Void
    private let onStage: (String) -> Void

    private let stateLock = NSLock()
    private let ioQueue = DispatchQueue(label: "audiodl.line-reader")
    private var buffers: [Bool: String] = [false: "", true: ""]
    private var cancelled = false
    private var process: Process?
    private var currentStage = ""

    init(request: DownloadRequest,
         onProgress: @escaping ProgressHandler,
         onTitle: @escaping (String) -> Void,
         onStage: @escaping (String) -> Void) {
        self.request = request
        self.onProgress = onProgress
        self.onTitle = onTitle
        self.onStage = onStage
    }

    var isCancelled: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return cancelled
    }

    func cancel() {
        stateLock.lock()
        cancelled = true
        let running = process
        stateLock.unlock()
        running?.terminate()
    }

    func run(completion: @escaping (DownloadResult) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            completion(self.perform())
        }
    }

    private func setStage(_ stage: String) {
        guard stage != currentStage else { return }
        currentStage = stage
        onStage(stage)
    }

    private func perform() -> DownloadResult {
        if isCancelled { return .cancelled }
        if let cookieError = cookieFileError() { return .failure(cookieError) }
        try? FileManager.default.createDirectory(at: request.outputDirectory, withIntermediateDirectories: true)
        let primary = runYtDlp()
        if case .cancelled = primary { return primary }
        if case .success = primary { return primary }
        if isCancelled { return .cancelled }
        if !request.format.isVideo, directAudioExtension != nil {
            return runDirectFallback()
        }
        return primary
    }

    private var directAudioExtension: String? {
        guard let url = URL(string: request.url) else { return nil }
        let ext = url.pathExtension.lowercased()
        let known: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "ogg", "opus", "wma", "aiff", "aif", "alac", "mp4"]
        return known.contains(ext) ? ext : nil
    }

    // MARK: - yt-dlp

    private func cookieFileError() -> String? {
        let cookieFile = (request.cookiesFile as NSString).expandingTildeInPath
        guard !cookieFile.isEmpty else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: cookieFile, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return "쿠키 파일을 찾을 수 없습니다: \(cookieFile)"
        }
        return nil
    }

    private func runYtDlp() -> DownloadResult {
        setStage("다운로드 준비 중")
        let cookieFile = (request.cookiesFile as NSString).expandingTildeInPath

        var args: [String] = [
            "--ignore-config",
            "--newline",
            "--no-colors",
            "--no-playlist",
            "--retries", "3",
            "--fragment-retries", "3",
            "--socket-timeout", "30",
            "--progress",
            "--progress-template",
            "download:PROG|%(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s",
            "--print", "TITLE|%(title)s",
            "--print", "after_move:FILE|%(filepath)s",
            "-o", request.outputDirectory.appendingPathComponent("%(title).150s.%(ext)s").path
        ]

        if request.format.isVideo {
            args += [
                "-f", Self.videoFormatSelector(height: request.videoHeight),
                "--merge-output-format", "mp4",
                "--remux-video", "mp4"
            ]
            if request.embedMetadata {
                args.append("--embed-metadata")
            }
        } else {
            args += ["-x", "--audio-format", request.format.ytdlpName]
            if request.embedMetadata && (request.format == .flac || request.format == .mp3) {
                args.append("--embed-metadata")
            }
            if request.embedThumbnail && request.format == .mp3 {
                args.append("--embed-thumbnail")
            }
            if request.format == .mp3 {
                args += ["--audio-quality", "0"]
            }
        }

        if !cookieFile.isEmpty {
            args += ["--cookies", cookieFile]
        } else if !request.cookiesBrowser.isEmpty {
            args += ["--cookies-from-browser", request.cookiesBrowser]
        }

        args.append(request.url)

        var lastFilePath: String?
        var existingPath: String?
        var destinationPath: String?
        var errorLines: [String] = []

        let status = runProcess(executable: request.ytdlpPath,
                                arguments: args,
                                environment: toolEnvironment()) { [weak self] line, isError in
            guard let self else { return }
            let clean = Self.stripANSI(line).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }

            if clean.hasPrefix("PROG|") {
                self.setStage("다운로드 중")
                let parts = clean.split(separator: "|", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count >= 4 {
                    let percentText = parts[1].replacingOccurrences(of: "%", with: "")
                    let percent = Double(percentText) ?? 0
                    let speed = Self.metric(parts[2])
                    let eta = Self.metric(parts[3])
                    self.onProgress(min(max(percent / 100.0, 0), 1), speed, eta)
                }
            } else if clean.hasPrefix("TITLE|") {
                let value = String(clean.dropFirst("TITLE|".count)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty, value != "NA" { self.onTitle(value) }
            } else if clean.hasPrefix("FILE|") {
                lastFilePath = String(clean.dropFirst("FILE|".count)).trimmingCharacters(in: .whitespaces)
            } else if clean.contains("[download] Destination: ") {
                destinationPath = clean.components(separatedBy: "[download] Destination: ").last?
                    .trimmingCharacters(in: .whitespaces)
                self.setStage("다운로드 중")
            } else if clean.contains("has already been downloaded") {
                var path = clean
                if let range = path.range(of: " has already been downloaded") {
                    path = String(path[..<range.lowerBound])
                }
                path = path.replacingOccurrences(of: "[download] ", with: "")
                existingPath = path.trimmingCharacters(in: .whitespaces)
            } else if clean.contains("[ExtractAudio] Destination: ") {
                lastFilePath = clean.components(separatedBy: "[ExtractAudio] Destination: ").last?
                    .trimmingCharacters(in: .whitespaces)
                self.setStage("변환 중")
            } else if clean.contains("[Merger]") {
                self.setStage("병합 중")
            } else if clean.contains("[Metadata]") || clean.contains("[EmbedThumbnail]") || clean.contains("[Fixup") {
                self.setStage("후처리 중")
            } else if isError, clean.contains("ERROR:") {
                errorLines.append(clean)
            }
        }

        if isCancelled { return .cancelled }
        if status == 0 {
            return .success(lastFilePath ?? existingPath ?? destinationPath)
        }
        return .failure(friendlyError(lines: errorLines))
    }

    private func toolEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let ffmpegDir = (request.ffmpegPath as NSString).deletingLastPathComponent
        let ytdlpDir = (request.ytdlpPath as NSString).deletingLastPathComponent
        let prefix = [ffmpegDir, ytdlpDir, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        environment["PATH"] = (prefix + [environment["PATH"] ?? ""]).joined(separator: ":")
        environment["PYTHONIOENCODING"] = "utf-8"
        environment["LC_ALL"] = "en_US.UTF-8"
        return environment
    }

    private static func videoFormatSelector(height: Int) -> String {
        let limit = height > 0 ? "[height<=?\(height)]" : ""
        return [
            "bv*[vcodec^=avc1]\(limit)+ba[acodec^=mp4a]",
            "bv*[ext=mp4]\(limit)+ba[ext=m4a]",
            "bv*\(limit)+ba",
            "b\(limit)",
            "b"
        ].joined(separator: "/")
    }

    // MARK: - Direct file fallback (curl + ffmpeg)

    private func runDirectFallback() -> DownloadResult {
        let directory = request.outputDirectory
        let sourceExt = directAudioExtension ?? "audio"
        let temporary = directory.appendingPathComponent(".audiodl-\(UUID().uuidString).\(sourceExt)")
        var errors: [String] = []

        setStage("직접 다운로드 중")
        var curlArguments = [
            "-L", "--fail", "--silent", "--show-error",
            "--retry", "2", "--retry-delay", "1",
            "--continue-at", "-", "--progress-bar",
            "-o", temporary.path
        ]
        let cookieFile = (request.cookiesFile as NSString).expandingTildeInPath
        if !cookieFile.isEmpty {
            curlArguments += ["-b", cookieFile]
        }
        curlArguments.append(request.url)
        let curlStatus = runProcess(executable: "/usr/bin/curl", arguments: curlArguments) { [weak self] line, isError in
            guard let self, isError else { return }
            if let percent = Self.percent(in: line) {
                self.onProgress(min(max(percent / 100.0, 0), 0.95), "", "")
            }
            if line.contains("curl:") { errors.append(line.trimmingCharacters(in: .whitespaces)) }
        }

        if isCancelled {
            try? FileManager.default.removeItem(at: temporary)
            return .cancelled
        }
        guard curlStatus == 0, FileManager.default.fileExists(atPath: temporary.path) else {
            try? FileManager.default.removeItem(at: temporary)
            let message = errors.last.map { "직접 다운로드 실패: \($0)" } ?? "직접 다운로드 실패 (curl \(curlStatus))"
            return .failure(message)
        }

        onProgress(0.96, "", "")
        setStage("변환 중")

        let base = baseName(from: request.url)
        if request.format == .copy {
            let destination = FileNaming.uniqueURL(in: directory, name: base, ext: sourceExt)
            do {
                try FileManager.default.moveItem(at: temporary, to: destination)
                onProgress(1, "", "")
                return .success(destination.path)
            } catch {
                try? FileManager.default.removeItem(at: temporary)
                return .failure("저장 실패: \(error.localizedDescription)")
            }
        }

        guard let outputExt = request.format.fileExtension else { return .failure("지원하지 않는 포맷") }
        let destination = FileNaming.uniqueURL(in: directory, name: base, ext: outputExt)
        var ffArgs = ["-hide_banner", "-loglevel", "error", "-y", "-i", temporary.path, "-vn"]
        if request.embedMetadata && request.format != .wav {
            ffArgs += ["-map_metadata", "0"]
        }
        switch request.format {
        case .flac: ffArgs += ["-c:a", "flac"]
        case .wav: ffArgs += ["-c:a", "pcm_s16le"]
        case .mp3: ffArgs += ["-c:a", "libmp3lame", "-q:a", "0"]
        case .copy: break
        case .mp4: break
        }
        ffArgs.append(destination.path)

        var ffmpegErrors: [String] = []
        let ffmpegStatus = runProcess(executable: request.ffmpegPath, arguments: ffArgs) { line, _ in
            if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ffmpegErrors.append(line)
            }
        }

        if isCancelled {
            try? FileManager.default.removeItem(at: temporary)
            try? FileManager.default.removeItem(at: destination)
            return .cancelled
        }
        guard ffmpegStatus == 0, FileManager.default.fileExists(atPath: destination.path) else {
            try? FileManager.default.removeItem(at: temporary)
            try? FileManager.default.removeItem(at: destination)
            return .failure(ffmpegErrors.last ?? "ffmpeg 변환 실패 (\(ffmpegStatus))")
        }
        try? FileManager.default.removeItem(at: temporary)
        onProgress(1, "", "")
        return .success(destination.path)
    }

    private func baseName(from urlString: String) -> String {
        guard let url = URL(string: urlString) else { return "audio" }
        let name = url.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? ""
        return name.isEmpty ? "audio" : FileNaming.sanitized(name)
    }

    // MARK: - Process runner

    private func runProcess(executable: String,
                            arguments: [String],
                            environment: [String: String]? = nil,
                            onLine: @escaping (String, Bool) -> Void) -> Int32 {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            onLine("ERROR: 실행 파일을 찾을 수 없습니다: \(executable)", true)
            return -1
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        if let environment { proc.environment = environment }
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        stateLock.lock()
        if cancelled {
            stateLock.unlock()
            return -2
        }
        process = proc
        stateLock.unlock()
        defer {
            stateLock.lock()
            process = nil
            stateLock.unlock()
        }

        do {
            try proc.run()
        } catch {
            onLine("ERROR: 프로세스 실행 실패: \(error.localizedDescription)", true)
            return -1
        }

        let group = DispatchGroup()
        for (pipe, isError) in [(outPipe, false), (errPipe, true)] {
            group.enter()
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let handle = pipe.fileHandleForReading
                while true {
                    let data = handle.availableData
                    if data.isEmpty { break }
                    guard let text = String(data: data, encoding: .utf8) else { continue }
                    self?.feed(text, isError: isError, onLine: onLine)
                }
                group.leave()
            }
        }
        proc.waitUntilExit()
        group.wait()
        return proc.terminationStatus
    }

    private func feed(_ text: String, isError: Bool, onLine: (String, Bool) -> Void) {
        ioQueue.sync {
            var buffer = buffers[isError] ?? ""
            buffer += text
            while let index = buffer.firstIndex(where: { $0 == "\n" || $0 == "\r" }) {
                let line = String(buffer[..<index])
                buffer = String(buffer[buffer.index(after: index)...])
                if !line.isEmpty { onLine(line, isError) }
            }
            buffers[isError] = buffer
        }
    }

    // MARK: - Helpers

    private static let ansiRegex = try! NSRegularExpression(pattern: "\u{001B}\\[[0-9;]*[A-Za-z]")
    private static let percentRegex = try! NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)%"#)

    private static func stripANSI(_ value: String) -> String {
        let range = NSRange(value.startIndex..., in: value)
        return ansiRegex.stringByReplacingMatches(in: value, range: range, withTemplate: "")
    }

    private static func percent(in line: String) -> Double? {
        let range = NSRange(line.startIndex..., in: line)
        guard let match = percentRegex.firstMatch(in: line, range: range),
              let matchRange = Range(match.range(at: 1), in: line),
              let value = Double(line[matchRange]) else { return nil }
        return value
    }

    private static func metric(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed == "N/A" || trimmed.lowercased().contains("unknown") {
            return ""
        }
        return trimmed
    }

    private func friendlyError(lines: [String]) -> String {
        let joined = lines.joined(separator: "\n")
        let lower = joined.lowercased()
        if joined.contains("Unsupported URL") { return "지원하지 않는 URL입니다." }
        if joined.contains("HTTP Error 404") { return "404: 파일을 찾을 수 없습니다." }
        if joined.contains("HTTP Error 403") { return "403: 접근이 거부되었습니다." }
        if lower.contains("you do not have access") || lower.contains("do not have access to this post") {
            return "이 게시물에 접근 권한이 없습니다. 로그인 또는 멤버십(후원) 권한이 필요합니다."
        }
        if lower.contains("failed to decrypt") || lower.contains("failed to extract") ||
            lower.contains("could not find") && lower.contains("cookie") ||
            lower.contains("keychain") || lower.contains("cookie database") {
            return "브라우저 쿠키를 읽지 못했습니다. 브라우저를 종료한 뒤 다시 시도하거나 쿠키 파일(cookies.txt)을 사용하세요."
        }
        if joined.contains("Private video") || joined.contains("members-only") { return "비공개 또는 멤버 전용 영상입니다." }
        if joined.contains("Sign in to confirm") || lower.contains("login required") || lower.contains("sign in") || lower.contains("cookies") {
            return "로그인이 필요한 콘텐츠입니다. 설정 → 인증에서 브라우저 쿠키나 쿠키 파일을 지정하세요."
        }
        if joined.contains("ffmpeg not found") || joined.contains("ffprobe") { return "ffmpeg를 찾을 수 없습니다. 설정에서 경로를 확인하세요." }
        if joined.contains("Requested format is not available") { return "사용 가능한 오디오 형식이 없습니다." }
        if joined.contains("Video unavailable") || joined.contains("This video is unavailable") { return "사용할 수 없는 영상입니다." }
        if let last = lines.last(where: { $0.contains("ERROR:") }) ?? lines.last {
            let cleaned = last.replacingOccurrences(of: "ERROR: ", with: "")
            return cleaned.count > 240 ? String(cleaned.prefix(240)) + "…" : cleaned
        }
        return "다운로드에 실패했습니다."
    }
}
