import SwiftUI

struct DownloadRow: View {
    let item: DownloadItem
    @EnvironmentObject private var manager: DownloadManager

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            statusBadge
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    statusChip
                    Spacer(minLength: 0)
                    Text(item.formatLabel)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }

                Text(item.url)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if item.status == .running {
                    ProgressView(value: min(max(item.progress, 0), 1))
                        .progressViewStyle(.linear)
                        .tint(.accentColor)
                    HStack(spacing: 9) {
                        Text("\(Int(item.progress * 100))%")
                        if !item.speed.isEmpty { Text(item.speed) }
                        if !item.eta.isEmpty { Text("남은 시간 \(item.eta)") }
                        if let detail = item.detail { Text(detail) }
                        Spacer()
                    }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                } else if item.status == .queued {
                    HStack(spacing: 9) {
                        Text("대기 중")
                        if let detail = item.detail, detail != "다운로드 준비 중" {
                            Text(detail)
                        }
                        Spacer()
                    }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                } else if item.status == .failed {
                    Text(item.detail ?? "다운로드에 실패했습니다.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.red.opacity(0.85))
                        .lineLimit(2)
                } else if item.status == .done {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.green)
                        Text(outputName)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } else if item.status == .cancelled {
                    Text("취소됨")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)
            trailingButtons
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06)))
    }

    private var outputName: String {
        guard let path = item.outputPath else { return "저장 완료" }
        return URL(fileURLWithPath: path).lastPathComponent
    }

    private var statusColor: Color {
        switch item.status {
        case .queued: return .secondary
        case .running: return .accentColor
        case .done: return .green
        case .failed: return .red
        case .cancelled: return .secondary
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        ZStack {
            Circle()
                .fill(statusColor.opacity(0.14))
                .frame(width: 26, height: 26)
            switch item.status {
            case .queued:
                Image(systemName: "clock")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(statusColor)
            case .running:
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.7)
            case .done:
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(statusColor)
            case .failed:
                Image(systemName: "exclamationmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(statusColor)
            case .cancelled:
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(statusColor)
            }
        }
    }

    private var statusChip: some View {
        Text(item.status.label)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(statusColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(statusColor.opacity(0.12)))
    }

    @ViewBuilder
    private var trailingButtons: some View {
        HStack(spacing: 4) {
            if item.status == .done, let path = item.outputPath {
                iconButton("folder", help: "Finder에서 보기") {
                    manager.reveal(path: path)
                }
            } else if item.status == .failed {
                iconButton("arrow.clockwise", help: "다시 시도") {
                    manager.retry(item)
                }
            }

            if item.status == .running || item.status == .queued {
                iconButton("stop.circle", help: "취소") {
                    manager.cancel(item)
                }
            }

            iconButton("xmark", help: "목록에서 제거") {
                manager.remove(item)
            }
        }
        .padding(.top, 2)
    }

    private func iconButton(_ systemName: String,
                            help: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help(help)
    }
}
