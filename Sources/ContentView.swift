import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var manager: DownloadManager
    @State private var urlText = ""
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            inputBar
            Divider().overlay(Color.primary.opacity(0.07))
            queueArea
            Divider().overlay(Color.primary.opacity(0.07))
            footer
        }
        .background(background)
        .frame(minWidth: 820, idealWidth: 900, minHeight: 580, idealHeight: 680)
        .onDrop(of: [.url, .fileURL, .plainText], isTargeted: $manager.isDropTargeted, perform: handleDrop)
        .overlay { if manager.isDropTargeted { dropOverlay } }
        .overlay(alignment: .bottom) { toastView }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: manager.toast)
        .sheet(isPresented: $manager.showSettings) {
            SettingsView().environmentObject(manager)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color(red: 0.16, green: 0.78, blue: 0.72),
                                 Color(red: 0.10, green: 0.52, blue: 0.92)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing))
                    .frame(width: 44, height: 44)
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                Image(systemName: "waveform")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("AudioDL")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                Text("URL에서 음원·영상을 내려받아 저장")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            outputFolderButton

            Button { manager.showSettings = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("설정 (⌘,)")
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private var outputFolderButton: some View {
        Button { manager.chooseOutputDirectory() } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                Text(manager.outputDirectory.lastPathComponent.isEmpty
                     ? manager.outputDirectory.path
                     : manager.outputDirectory.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .help(manager.outputDirectory.path)
    }

    // MARK: - Input

    private var inputBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "link")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("영상 또는 음원 URL을 붙여넣으세요", text: $urlText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($inputFocused)
                    .onSubmit(commitInput)
                Button {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        urlText = text
                        inputFocused = true
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("클립보드에서 붙여넣기")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.65)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08)))

            Button(action: commitInput) {
                Label("추가", systemImage: "plus")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
    }

    // MARK: - Queue

    @ViewBuilder
    private var queueArea: some View {
        if manager.items.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(manager.items) { item in
                        DownloadRow(item: item)
                    }
                }
                .padding(16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 13) {
            Spacer()
            ZStack {
                Circle()
                    .fill(Color.primary.opacity(0.045))
                    .frame(width: 104, height: 104)
                Image(systemName: "arrow.down.circle.dotted")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(.secondary)
            }
            Text("다운로드할 URL을 추가하세요")
                .font(.system(size: 15, weight: .semibold))
            Text("URL을 붙여넣거나 창으로 끌어다 놓으면 목록에 추가됩니다.\nYouTube, SoundCloud, 직접 파일 링크를 지원합니다.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            HStack(spacing: 6) {
                chip("YouTube")
                chip("SoundCloud")
                chip("직접 파일")
            }
            .padding(.top, 2)
            Button { manager.addFromClipboard() } label: {
                Label("클립보드에서 붙여넣기", systemImage: "doc.on.clipboard")
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.primary.opacity(0.05)))
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Picker("", selection: $manager.format) {
                        ForEach(AudioFormat.allCases) { format in
                            Text(format.label).tag(format)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 300)
                    .disabled(manager.isRunning)

                    if manager.format == .mp4 {
                        Picker("", selection: $manager.videoHeight) {
                            ForEach(VideoResolution.allCases) { resolution in
                                Text(resolution.label).tag(resolution.rawValue)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 104)
                        .disabled(manager.isRunning)
                        .help("MP4 해상도")
                    }
                }
                Text(manager.format.detail)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }

            Text(manager.summaryText)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.leading, 4)

            Spacer()

            if manager.hasFinishedItems && !manager.isRunning {
                Button("완료 항목 정리") { manager.clearFinished() }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
            }

            if manager.isRunning {
                Button(role: .destructive) { manager.stopAll() } label: {
                    Text("모두 중지")
                }
                .controlSize(.large)
            }

            Button { manager.startAll() } label: {
                Label("다운로드 시작", systemImage: "arrow.down.circle.fill")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!manager.canStart)
            .keyboardShortcut("r", modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Helpers

    private var background: some View {
        LinearGradient(
            colors: [
                Color(nsColor: .windowBackgroundColor),
                Color(nsColor: .windowBackgroundColor),
                Color(red: 0.10, green: 0.60, blue: 0.70).opacity(0.045)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var dropOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.8),
                              style: StrokeStyle(lineWidth: 2, dash: [9, 6]))
            VStack(spacing: 10) {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Color.accentColor)
                Text("여기에 놓으면 목록에 추가됩니다")
                    .font(.system(size: 14, weight: .semibold))
            }
        }
        .padding(14)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast = manager.toast {
            Text(toast)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(.ultraThinMaterial))
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
                .padding(.bottom, 78)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func commitInput() {
        let text = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        manager.add(rawText: text)
        urlText = ""
        inputFocused = true
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    let extensionName = url.pathExtension.lowercased()
                    if ["txt", "md", "csv", "list"].contains(extensionName),
                       let text = try? String(contentsOf: url, encoding: .utf8) {
                        manager.add(rawText: text)
                    } else {
                        manager.add(rawText: url.absoluteString)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                    if let url = item as? URL {
                        manager.add(rawText: url.absoluteString)
                    } else if let data = item as? Data,
                              let url = URL(dataRepresentation: data, relativeTo: nil) {
                        manager.add(rawText: url.absoluteString)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                    if let text = item as? String {
                        manager.add(rawText: text)
                    } else if let data = item as? Data,
                              let text = String(data: data, encoding: .utf8) {
                        manager.add(rawText: text)
                    }
                }
            }
        }
        return true
    }
}
