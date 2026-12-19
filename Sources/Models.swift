import Foundation

enum AudioFormat: String, CaseIterable, Identifiable, Codable {
    case flac
    case wav
    case mp3
    case copy
    case mp4

    var id: String { rawValue }

    var isVideo: Bool { self == .mp4 }

    var label: String {
        switch self {
        case .flac: return "FLAC"
        case .wav: return "WAV"
        case .mp3: return "MP3"
        case .copy: return "원본"
        case .mp4: return "MP4"
        }
    }

    var detail: String {
        switch self {
        case .flac: return "무손실 압축 (권장)"
        case .wav: return "무압축 무손실 (용량 큼)"
        case .mp3: return "MP3 VBR 최고 음질"
        case .copy: return "원본 오디오 형식 유지 (재인코딩 없음)"
        case .mp4: return "동영상 파일 (H.264/AAC 우선)"
        }
    }

    var fileExtension: String? {
        switch self {
        case .flac: return "flac"
        case .wav: return "wav"
        case .mp3: return "mp3"
        case .copy: return nil
        case .mp4: return "mp4"
        }
    }

    var ytdlpName: String {
        switch self {
        case .copy: return "best"
        default: return rawValue
        }
    }
}

enum VideoResolution: Int, CaseIterable, Identifiable {
    case best = 0
    case p2160 = 2160
    case p1440 = 1440
    case p1080 = 1080
    case p720 = 720
    case p480 = 480
    case p360 = 360

    var id: Int { rawValue }

    var label: String {
        self == .best ? "최고 화질" : "\(rawValue)p"
    }
}

enum CookieBrowser: String, CaseIterable, Identifiable {
    case none = ""
    case chrome
    case safari
    case firefox
    case edge
    case brave

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "사용 안 함"
        case .chrome: return "Chrome"
        case .safari: return "Safari"
        case .firefox: return "Firefox"
        case .edge: return "Microsoft Edge"
        case .brave: return "Brave"
        }
    }

    var ytdlpName: String? {
        self == .none ? nil : rawValue
    }
}

enum DownloadStatus: Equatable {
    case queued
    case running
    case done
    case failed
    case cancelled

    var label: String {
        switch self {
        case .queued: return "대기"
        case .running: return "다운로드 중"
        case .done: return "완료"
        case .failed: return "실패"
        case .cancelled: return "취소됨"
        }
    }
}

struct DownloadItem: Identifiable, Equatable {
    let id: UUID
    var url: String
    var title: String
    var status: DownloadStatus = .queued
    var progress: Double = 0
    var speed: String = ""
    var eta: String = ""
    var detail: String?
    var outputPath: String?
    var startedAt: Date?
    var finishedAt: Date?
    var format: AudioFormat = .flac
    var videoHeight: Int = 0

    var formatLabel: String {
        if format == .mp4 {
            return videoHeight > 0 ? "MP4 \(videoHeight)p" : "MP4 최고"
        }
        return format.label
    }

    init(url: String, format: AudioFormat = .flac) {
        self.id = UUID()
        self.url = url
        self.title = Self.displayName(for: url)
        self.format = format
    }

    static func displayName(for urlString: String) -> String {
        guard let url = URL(string: urlString) else { return urlString }
        let last = (url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !last.isEmpty, last != "/" { return last }
        return url.host ?? urlString
    }
}

enum FileNaming {
    private static let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")

    static func sanitized(_ raw: String) -> String {
        var name = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
        name = name.components(separatedBy: invalid).joined(separator: "-")
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = "audio" }
        if name.count > 150 { name = String(name.prefix(150)) }
        return name
    }

    static func uniqueURL(in directory: URL, name: String, ext: String) -> URL {
        let base = sanitized(name)
        var candidate = directory.appendingPathComponent("\(base).\(ext)")
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base) (\(index)).\(ext)")
            index += 1
        }
        return candidate
    }
}

enum ToolLocator {
    static func find(_ name: String) -> String? {
        let candidates = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func resolve(saved: String?, name: String) -> String {
        if let saved, FileManager.default.isExecutableFile(atPath: saved) {
            return saved
        }
        return find(name) ?? saved ?? ""
    }

    static func version(of path: String) -> String? {        guard !path.isEmpty, FileManager.default.isExecutableFile(atPath: path) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        let isFfmpeg = URL(fileURLWithPath: path).lastPathComponent.lowercased().hasPrefix("ffmpeg")
        process.arguments = [isFfmpeg ? "-version" : "--version"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let output = String(data: data, encoding: .utf8)?
            .split(separator: "\n").first.map(String.init) ?? ""
        guard !output.isEmpty else { return nil }
        if output.hasPrefix("ffmpeg version ") {
            let rest = output.dropFirst("ffmpeg version ".count)
            return String(rest.prefix(while: { !$0.isWhitespace }))
        }
        return String(output.prefix(40))
    }
}
