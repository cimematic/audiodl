import Foundation

enum CLIRunner {
    static func run(arguments: [String]) -> Never {
        var target: String?
        var format: AudioFormat = .flac
        var resolution = 1080
        var output = NSHomeDirectory() + "/Music/AudioDL"
        var cookiesFile = ""
        var cookiesBrowser = ""

        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--cli":
                break
            case "-f", "--format":
                index += 1
                if index < arguments.count {
                    format = AudioFormat(rawValue: arguments[index]) ?? .flac
                }
            case "-o", "--out":
                index += 1
                if index < arguments.count {
                    output = arguments[index]
                }
            case "-r", "--resolution":
                index += 1
                if index < arguments.count {
                    let value = arguments[index].lowercased()
                    if value == "best" {
                        resolution = 0
                    } else if let height = Int(value) {
                        resolution = height
                    }
                }
            case "--cookies":
                index += 1
                if index < arguments.count {
                    cookiesFile = arguments[index]
                }
            case "--cookies-from-browser":
                index += 1
                if index < arguments.count {
                    cookiesBrowser = arguments[index]
                }
            case "-h", "--help":
                printUsage()
                exit(0)
            default:
                if target == nil, !argument.hasPrefix("-") {
                    target = argument
                }
            }
            index += 1
        }

        guard let target else {
            printUsage()
            exit(2)
        }
        guard let ytdlp = ToolLocator.find("yt-dlp"),
              let ffmpeg = ToolLocator.find("ffmpeg") else {
            FileHandle.standardError.write("yt-dlp 또는 ffmpeg를 찾을 수 없습니다.\n".data(using: .utf8)!)
            exit(2)
        }

        let directory = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        let request = DownloadRequest(
            id: UUID(),
            url: target,
            format: format,
            outputDirectory: directory,
            ytdlpPath: ytdlp,
            ffmpegPath: ffmpeg,
            embedMetadata: true,
            embedThumbnail: false,
            videoHeight: resolution,
            cookiesFile: cookiesFile.isEmpty ? "" : (cookiesFile as NSString).expandingTildeInPath,
            cookiesBrowser: cookiesFile.isEmpty ? cookiesBrowser : ""
        )

        var lastPercent = -1
        let task = DownloadTask(
            request: request,
            onProgress: { percent, speed, eta in
                let value = Int(percent * 100)
                guard value != lastPercent, value % 5 == 0 else { return }
                lastPercent = value
                var suffix = ""
                if !speed.isEmpty { suffix += " \(speed)" }
                if !eta.isEmpty { suffix += " ETA \(eta)" }
                print("진행 \(value)%\(suffix)")
            },
            onTitle: { title in
                print("제목: \(title)")
            },
            onStage: { stage in
                print(stage)
            }
        )

        let semaphore = DispatchSemaphore(value: 0)
        var result: DownloadResult = .failure("알 수 없는 오류")
        task.run { value in
            result = value
            semaphore.signal()
        }
        semaphore.wait()

        switch result {
        case .success(let path):
            print("완료: \(path ?? directory.path)")
            exit(0)
        case .failure(let message):
            FileHandle.standardError.write("실패: \(message)\n".data(using: .utf8)!)
            exit(1)
        case .cancelled:
            exit(130)
        }
    }

    static func printUsage() {
        let text = """
        AudioDL — URL 음원 다운로더

        사용법:
          audiodl <URL> [-f flac|wav|mp3|copy|mp4] [-r 2160|1440|1080|720|480|360|best] [-o 저장폴더]
                 [--cookies cookies.txt | --cookies-from-browser chrome[:Profile 1]]
          audiodl --cli <URL> [옵션]
          audiodl --help

        예시:
          audiodl "https://youtu.be/..." -f flac -o ~/Music
          audiodl "https://youtu.be/..." -f mp4 -r 1080 -o ~/Movies
          audiodl "<회원 전용 URL>" -f mp4 --cookies-from-browser chrome
        """
        print(text)
    }
}
