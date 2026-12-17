import SwiftUI
import AppKit

enum Snapshotter {
    static func run(outputPath: String) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let manager = DownloadManager()
        let originalFormat = manager.format
        let originalHeight = manager.videoHeight
        manager.items = [
            sample(url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
                   title: "샘플 음원 — 진행 중", status: .running, progress: 0.42,
                   speed: "2.1MiB/s", eta: "00:12", detail: "다운로드 중"),
            sample(url: "https://www.youtube.com/watch?v=video-sample",
                   title: "영상 샘플", status: .queued, progress: 0,
                   format: .mp4, videoHeight: 1080),
            sample(url: "https://soundcloud.com/artist/track-name",
                   title: "Sample Track", status: .queued, progress: 0),
            sample(url: "https://download.samplelib.com/mp3/sample-3s.mp3",
                   title: "sample-3s", status: .done, progress: 1,
                   outputPath: NSHomeDirectory() + "/Music/AudioDL/sample-3s.flac"),
            sample(url: "https://example.com/broken-link",
                   title: "broken-link", status: .failed, progress: 0,
                   detail: "404: 파일을 찾을 수 없습니다.")
        ]
        manager.format = .mp4
        manager.videoHeight = 1080

        let root = ContentView().environmentObject(manager)
        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(x: 0, y: 0, width: 900, height: 680)
        hosting.layoutSubtreeIfNeeded()

        RunLoop.main.run(until: Date().addingTimeInterval(0.6))

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            FileHandle.standardError.write("스냅샷 생성 실패\n".data(using: .utf8)!)
            exit(1)
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        manager.format = originalFormat
        manager.videoHeight = originalHeight
        guard let data = rep.representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write("PNG 인코딩 실패\n".data(using: .utf8)!)
            exit(1)
        }
        do {
            try data.write(to: URL(fileURLWithPath: outputPath))
            print("스냅샷 저장: \(outputPath)")
            exit(0)
        } catch {
            FileHandle.standardError.write("저장 실패: \(error.localizedDescription)\n".data(using: .utf8)!)
            exit(1)
        }
    }

    private static func sample(url: String,
                               title: String,
                               status: DownloadStatus,
                               progress: Double,
                               speed: String = "",
                               eta: String = "",
                               detail: String? = nil,
                               outputPath: String? = nil,
                               format: AudioFormat = .flac,
                               videoHeight: Int = 0) -> DownloadItem {
        var item = DownloadItem(url: url)
        item.title = title
        item.status = status
        item.progress = progress
        item.speed = speed
        item.eta = eta
        item.detail = detail
        item.outputPath = outputPath
        item.format = format
        item.videoHeight = videoHeight
        return item
    }
}
