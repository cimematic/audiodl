import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var manager: DownloadManager
    @Environment(\.dismiss) private var dismiss
    @State private var versions = "확인 중…"

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("설정")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button("닫기") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            Form {
                Section("다운로드 도구") {
                    toolRow(title: "yt-dlp", path: $manager.ytdlpPath, toolName: "yt-dlp")
                    toolRow(title: "ffmpeg", path: $manager.ffmpegPath, toolName: "ffmpeg")
                    HStack {
                        Button("도구 확인") { checkVersions() }
                        Text(versions)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                    }
                }

                Section("저장") {
                    HStack {
                        Text("저장 폴더")
                        Spacer()
                        Text(manager.outputDirectory.path)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("변경") { manager.chooseOutputDirectory() }
                    }
                }

                Section("동작") {
                    Stepper("동시 다운로드: \(manager.maxConcurrent)개",
                            value: $manager.maxConcurrent, in: 1...6)
                    Toggle("메타데이터 태그 삽입", isOn: $manager.embedMetadata)
                    Toggle("커버 이미지 삽입 (MP3 전용)", isOn: $manager.embedThumbnail)
                    Toggle("완료 시 알림음", isOn: $manager.playSound)
                }

                Section("정보") {
                    HStack {
                        Text("버전")
                        Spacer()
                        Text("1.1.0")
                            .foregroundStyle(.secondary)
                    }
                    Text("AudioDL은 yt-dlp와 ffmpeg를 사용해 URL에서 오디오를 추출합니다. YouTube 등 스트리밍 소스는 원본이 손실 압축이므로 FLAC으로 저장해도 추가 손실은 없습니다.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .frame(width: 540, height: 510)
        .onAppear(perform: checkVersions)
    }

    private func toolRow(title: String,
                         path: Binding<String>,
                         toolName: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .frame(width: 56, alignment: .leading)
            TextField("경로", text: path)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
            Button("자동") {
                if let found = ToolLocator.find(toolName) {
                    path.wrappedValue = found
                }
            }
            .help("설치된 경로를 자동으로 찾습니다")
        }
    }

    private func checkVersions() {
        versions = "확인 중…"
        let ytdlp = manager.ytdlpPath
        let ffmpeg = manager.ffmpegPath
        DispatchQueue.global(qos: .userInitiated).async {
            let ytdlpVersion = ToolLocator.version(of: ytdlp)
            let ffmpegVersion = ToolLocator.version(of: ffmpeg)
            let text: String
            if let ytdlpVersion, let ffmpegVersion {
                text = "yt-dlp \(ytdlpVersion) · ffmpeg \(ffmpegVersion)"
            } else {
                text = "도구를 찾을 수 없습니다"
            }
            DispatchQueue.main.async {
                versions = text
            }
        }
    }
}
