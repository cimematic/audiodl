import Foundation
import AppKit

final class DownloadManager: ObservableObject {
    @Published var items: [DownloadItem] = []
    @Published var format: AudioFormat = .flac { didSet { persist() } }
    @Published var outputDirectory = URL(fileURLWithPath: NSHomeDirectory() + "/Music/AudioDL") { didSet { persist() } }
    @Published var embedMetadata = true { didSet { persist() } }
    @Published var embedThumbnail = false { didSet { persist() } }
    @Published var videoHeight = 1080 { didSet { persist() } }
    @Published var playSound = true { didSet { persist() } }
    @Published var maxConcurrent = 3 { didSet { queue.maxConcurrentOperationCount = maxConcurrent; persist() } }
    @Published var ytdlpPath = "" { didSet { persist() } }
    @Published var ffmpegPath = "" { didSet { persist() } }
    @Published var cookieBrowser: CookieBrowser = .none { didSet { persist() } }
    @Published var cookieProfile = "" { didSet { persist() } }
    @Published var cookiesFile = "" { didSet { persist() } }
    @Published var isDropTargeted = false
    @Published var showSettings = false
    @Published var toast: String?

    private let defaults = UserDefaults.standard
    private let queue = OperationQueue()
    private var tasks: [UUID: DownloadTask] = [:]
    private var operations: [UUID: Operation] = [:]
    private var lastSoundAt = Date.distantPast
    private var toastWorkItem: DispatchWorkItem?
    private var isLoading = true

    init() {
        queue.name = "audiodl.downloads"
        queue.qualityOfService = .userInitiated

        format = AudioFormat(rawValue: defaults.string(forKey: "format") ?? "") ?? .flac
        if let path = defaults.string(forKey: "outputDirectory"), !path.isEmpty {
            outputDirectory = URL(fileURLWithPath: path)
        }
        embedMetadata = defaults.object(forKey: "embedMetadata") as? Bool ?? true
        embedThumbnail = defaults.object(forKey: "embedThumbnail") as? Bool ?? false
        videoHeight = defaults.object(forKey: "videoHeight") as? Int ?? 1080
        playSound = defaults.object(forKey: "playSound") as? Bool ?? true
        let savedConcurrent = defaults.object(forKey: "maxConcurrent") as? Int ?? 3
        maxConcurrent = min(max(savedConcurrent, 1), 6)
        ytdlpPath = ToolLocator.resolve(saved: defaults.string(forKey: "ytdlpPath"), name: "yt-dlp")
        ffmpegPath = ToolLocator.resolve(saved: defaults.string(forKey: "ffmpegPath"), name: "ffmpeg")
        cookieBrowser = CookieBrowser(rawValue: defaults.string(forKey: "cookieBrowser") ?? "") ?? .none
        cookieProfile = defaults.string(forKey: "cookieProfile") ?? ""
        cookiesFile = defaults.string(forKey: "cookiesFile") ?? ""

        queue.maxConcurrentOperationCount = maxConcurrent
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        isLoading = false
    }

    // MARK: - Derived state

    var isRunning: Bool {
        items.contains { $0.status == .running } || !operations.isEmpty
    }

    var toolsAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: ytdlpPath)
            && FileManager.default.isExecutableFile(atPath: ffmpegPath)
    }

    var canStart: Bool {
        items.contains { $0.status == .queued || $0.status == .failed }
    }

    var hasFinishedItems: Bool {
        items.contains { $0.status == .done || $0.status == .failed || $0.status == .cancelled }
    }

    var summaryText: String {
        guard !items.isEmpty else { return "" }
        let running = items.filter { $0.status == .running }.count
        let queued = items.filter { $0.status == .queued }.count
        let done = items.filter { $0.status == .done }.count
        let failed = items.filter { $0.status == .failed }.count
        var parts: [String] = []
        if running > 0 { parts.append("진행 \(running)") }
        if queued > 0 { parts.append("대기 \(queued)") }
        if done > 0 { parts.append("완료 \(done)") }
        if failed > 0 { parts.append("실패 \(failed)") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Queue management

    func add(rawText: String) {
        let tokens = rawText
            .components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        DispatchQueue.main.async {
            var added = 0
            var duplicate = 0
            var invalid = 0
            for token in tokens {
                guard let url = URL(string: token),
                      let scheme = url.scheme?.lowercased(),
                      scheme == "http" || scheme == "https",
                      url.host != nil else {
                    invalid += 1
                    continue
                }
                if self.items.contains(where: { $0.url == token }) {
                    duplicate += 1
                    continue
                }
                self.items.append(DownloadItem(url: token, format: self.format))
                added += 1
            }
            if added > 0 {
                self.showToast("\(added)개 추가됨")
            } else if duplicate > 0 {
                self.showToast("이미 목록에 있는 URL입니다")
            } else if invalid > 0 {
                self.showToast("올바른 http(s) URL이 아닙니다")
            }
        }
    }

    func addFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showToast("클립보드에 텍스트가 없습니다")
            return
        }
        add(rawText: text)
    }

    func startAll() {
        guard toolsAvailable else {
            showToast("yt-dlp 또는 ffmpeg 경로를 확인하세요")
            showSettings = true
            return
        }
        let pending = items.filter { $0.status == .queued || $0.status == .failed }
        guard !pending.isEmpty else {
            showToast("대기 중인 항목이 없습니다")
            return
        }
        queue.maxConcurrentOperationCount = maxConcurrent
        for item in pending {
            enqueue(item)
        }
    }

    private func enqueue(_ item: DownloadItem) {
        let cookieFile = cookiesFile.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = cookieProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        var browserSpec = cookieBrowser.ytdlpName ?? ""
        if !browserSpec.isEmpty, !profile.isEmpty {
            browserSpec += ":\(profile)"
        }
        let request = DownloadRequest(
            id: item.id,
            url: item.url,
            format: format,
            outputDirectory: outputDirectory,
            ytdlpPath: ytdlpPath,
            ffmpegPath: ffmpegPath,
            embedMetadata: embedMetadata,
            embedThumbnail: embedThumbnail,
            videoHeight: videoHeight,
            cookiesFile: cookieFile.isEmpty ? "" : cookieFile,
            cookiesBrowser: cookieFile.isEmpty ? browserSpec : ""
        )

        update(item.id) {
            $0.status = .queued
            $0.progress = 0
            $0.speed = ""
            $0.eta = ""
            $0.detail = "다운로드 준비 중"
            $0.outputPath = nil
            $0.format = request.format
            $0.videoHeight = request.format.isVideo ? request.videoHeight : 0
            $0.finishedAt = nil
        }

        let task = DownloadTask(
            request: request,
            onProgress: { [weak self] percent, speed, eta in
                self?.update(item.id) {
                    guard $0.status == .running else { return }
                    $0.progress = percent
                    if !speed.isEmpty { $0.speed = speed }
                    if !eta.isEmpty { $0.eta = eta }
                }
            },
            onTitle: { [weak self] title in
                self?.update(item.id) { $0.title = title }
            },
            onStage: { [weak self] stage in
                self?.update(item.id) {
                    if $0.status == .running || $0.status == .queued {
                        $0.detail = stage
                    }
                }
            }
        )
        tasks[item.id] = task

        let operation = BlockOperation()
        operation.addExecutionBlock { [weak self, weak operation] in
            guard let self, let operation, !operation.isCancelled else { return }
            self.update(item.id) {
                $0.status = .running
                $0.startedAt = Date()
            }
            var result: DownloadResult?
            let semaphore = DispatchSemaphore(value: 0)
            task.run { value in
                result = value
                semaphore.signal()
            }
            semaphore.wait()
            guard let result else { return }
            self.finish(id: item.id, result: result)
        }
        operations[item.id] = operation
        queue.addOperation(operation)
    }

    private func finish(id: UUID, result: DownloadResult) {
        DispatchQueue.main.async {
            self.tasks[id] = nil
            self.operations[id] = nil

            guard let index = self.items.firstIndex(where: { $0.id == id }) else { return }
            var item = self.items[index]
            if item.status == .cancelled { return }

            item.finishedAt = Date()
            item.speed = ""
            item.eta = ""
            switch result {
            case .success(let path):
                item.status = .done
                item.progress = 1
                item.detail = nil
                if let path { item.outputPath = path }
            case .failure(let message):
                item.status = .failed
                item.progress = 0
                item.detail = message
            case .cancelled:
                item.status = .cancelled
                item.detail = nil
            }
            self.items[index] = item

            if !self.isRunning {
                self.playCompletionSoundIfNeeded()
            }
        }
    }

    func cancel(_ item: DownloadItem) {
        operations[item.id]?.cancel()
        tasks[item.id]?.cancel()
        operations[item.id] = nil
        tasks[item.id] = nil
        update(item.id) {
            guard $0.status != .done else { return }
            $0.status = .cancelled
            $0.detail = nil
            $0.speed = ""
            $0.eta = ""
            $0.progress = 0
        }
    }

    func stopAll() {
        let active = items.filter { $0.status == .running || $0.status == .queued }
        for item in active {
            cancel(item)
        }
        showToast("다운로드를 중지했습니다")
    }

    func retry(_ item: DownloadItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].status = .queued
        items[index].progress = 0
        items[index].detail = nil
        items[index].outputPath = nil
        startAll()
    }

    func remove(_ item: DownloadItem) {
        if item.status == .running || item.status == .queued {
            cancel(item)
        }
        DispatchQueue.main.async {
            self.items.removeAll { $0.id == item.id }
            self.tasks[item.id] = nil
            self.operations[item.id] = nil
        }
    }

    func clearFinished() {
        guard !isRunning else {
            showToast("진행 중에는 정리할 수 없습니다")
            return
        }
        items.removeAll { $0.status == .done || $0.status == .failed || $0.status == .cancelled }
    }

    private func update(_ id: UUID, _ mutate: @escaping (inout DownloadItem) -> Void) {
        DispatchQueue.main.async {
            guard let index = self.items.firstIndex(where: { $0.id == id }) else { return }
            var item = self.items[index]
            mutate(&item)
            self.items[index] = item
        }
    }

    // MARK: - Files & folders

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "선택"
        panel.message = "음원을 저장할 폴더를 선택하세요"
        panel.directoryURL = outputDirectory
        if panel.runModal() == .OK, let url = panel.url {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            outputDirectory = url
        }
    }

    func openOutputFolder() {
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(outputDirectory)
    }

    func reveal(path: String) {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(outputDirectory)
        }
    }

    // MARK: - Feedback & persistence

    func showToast(_ message: String) {
        DispatchQueue.main.async {
            self.toast = message
            self.toastWorkItem?.cancel()
            let work = DispatchWorkItem { self.toast = nil }
            self.toastWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
        }
    }

    private func playCompletionSoundIfNeeded() {
        guard playSound, Date().timeIntervalSince(lastSoundAt) > 1.5 else { return }
        guard items.contains(where: { $0.status == .done }) else { return }
        lastSoundAt = Date()
        NSSound(named: NSSound.Name("Glass"))?.play()
    }

    private func persist() {
        guard !isLoading else { return }
        defaults.set(format.rawValue, forKey: "format")
        defaults.set(outputDirectory.path, forKey: "outputDirectory")
        defaults.set(embedMetadata, forKey: "embedMetadata")
        defaults.set(embedThumbnail, forKey: "embedThumbnail")
        defaults.set(videoHeight, forKey: "videoHeight")
        defaults.set(playSound, forKey: "playSound")
        defaults.set(maxConcurrent, forKey: "maxConcurrent")
        defaults.set(ytdlpPath, forKey: "ytdlpPath")
        defaults.set(ffmpegPath, forKey: "ffmpegPath")
        defaults.set(cookieBrowser.rawValue, forKey: "cookieBrowser")
        defaults.set(cookieProfile, forKey: "cookieProfile")
        defaults.set(cookiesFile, forKey: "cookiesFile")
    }
}
