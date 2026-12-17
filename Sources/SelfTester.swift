import Foundation
import AppKit

enum SelfTester {
    static func run(outputDirectory: String) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let manager = DownloadManager()
        let originalOutput = manager.outputDirectory
        let originalFormat = manager.format
        manager.outputDirectory = URL(fileURLWithPath: outputDirectory)
        manager.format = .flac
        manager.embedMetadata = true

        print("도구: yt-dlp=\(manager.ytdlpPath), ffmpeg=\(manager.ffmpegPath)")
        manager.add(rawText: """
        https://download.samplelib.com/mp3/sample-3s.mp3
        https://download.samplelib.com/mp3/sample-6s.mp3
        https://example.com/definitely-not-an-audio-file
        """)

        spin(0.5)
        print("추가된 항목: \(manager.items.count)")
        guard manager.items.count == 3 else {
            print("실패: URL 3개가 추가되지 않았습니다")
            manager.outputDirectory = originalOutput
            exit(1)
        }

        manager.startAll()

        let deadline = Date().addingTimeInterval(150)
        while Date() < deadline {
            spin(0.25)
            let settled = !manager.items.isEmpty && manager.items.allSatisfy {
                $0.status == .done || $0.status == .failed || $0.status == .cancelled
            }
            if settled { break }
        }

        var failures: [DownloadItem] = []
        for item in manager.items {
            print("[\(item.status.label)] \(item.title) :: \(item.outputPath ?? item.detail ?? "")")
            if item.status != .done { failures.append(item) }
        }

        manager.outputDirectory = originalOutput
        manager.format = originalFormat

        if failures.count == 1, manager.items.filter({ $0.status == .done }).count == 2 {
            print("자체 테스트 통과: 다운로드 2건 성공, 실패 1건 감지")
            exit(0)
        }
        print("자체 테스트 실패: 성공 \(manager.items.filter { $0.status == .done }.count) / 실패 \(failures.count)")
        exit(1)
    }

    private static func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }
}
