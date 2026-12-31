import SwiftUI

struct HistoryRowView: View {
    let item: HistoryItem
    let outputFormat: OutputFormat
    let l10n: L10n
    let referenceDate: Date
    let isDeleting: Bool
    let onCopy: () -> Void
    let onDelete: () -> Void

    @State private var showCopied = false

    private var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(item.sizeBytes), countStyle: .file)
    }

    private var shortFormatBadge: String {
        item.mimeType
            .replacingOccurrences(of: "image/", with: "")
            .replacingOccurrences(of: "+xml", with: "")
            .uppercased()
    }

    private var displayKey: String {
        let components = item.key.split(separator: "/")
        if components.count >= 2 {
            return components.suffix(2).joined(separator: "/")
        }
        return item.key
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: handleCopy) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 34, height: 34)
                        .overlay {
                            Text(shortFormatBadge)
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(.primary.opacity(0.75))
                        }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(displayKey)
                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(.primary)

                            if showCopied {
                                Text(l10n.copiedBadge)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.green)
                            }
                        }

                        HStack(spacing: 6) {
                            Text(formattedSize)
                            Text("·")
                            Text(l10n.relativeTime(from: item.createdAt, now: referenceDate))
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(l10n.copyTooltip(formatName: outputFormat.displayName, formatted: outputFormat.format(url: item.publicURL)))

            Button(action: onDelete) {
                if isDeleting {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 16, height: 16)
                } else {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .disabled(isDeleting)
            .help(l10n.deleteTooltip)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(showCopied ? Color.green.opacity(0.12) : Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func handleCopy() {
        onCopy()
        withAnimation(.easeInOut(duration: 0.15)) {
            showCopied = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.easeInOut(duration: 0.2)) {
                showCopied = false
            }
        }
    }
}
