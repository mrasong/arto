import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PopoverView: View {
    @Bindable var uploadManager: UploadManager
    let openSettings: () -> Void
    let openAbout: () -> Void

    @State private var isDropTargeted = false
    @State private var referenceDate = Date()

    private var l10n: L10n {
        uploadManager.l10n
    }

    private var formatBinding: Binding<OutputFormat> {
        Binding(
            get: { uploadManager.config.outputFormat },
            set: { uploadManager.updateOutputFormat($0) }
        )
    }

    var body: some View {
        VStack(spacing: 12) {
            headerBar
            dropZone
            actionBar

            if let error = uploadManager.lastError {
                statusBanner(text: error, isError: true)
            } else if let status = uploadManager.statusMessage {
                statusBanner(text: status, isError: false)
            }

            Divider()

            historySection
        }
        .padding(14)
        .frame(width: 340)
        .frame(minHeight: 380, maxHeight: 500)
        .onAppear {
            uploadManager.historyStore.load()
            referenceDate = Date()
        }
        .onChange(of: uploadManager.historyStore.items.first?.id) { _, _ in
            referenceDate = Date()
        }
    }

    private var headerBar: some View {
        HStack(spacing: 6) {
            Label("Arto", systemImage: "photo.on.rectangle.angled")
                .font(.system(size: 14, weight: .semibold))

            Button(action: openAbout) {
                Text(AppInfo.shortVersion)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule()
                            .fill(Color.primary.opacity(0.08))
                    )
            }
            .buttonStyle(.plain)
            .help(l10n.menuAbout)

            Spacer()

            if !uploadManager.config.isConfigured || !uploadManager.credentials.isComplete {
                Button(l10n.configureR2) {
                    openSettings()
                }
                .font(.system(size: 11.5, weight: .medium))
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
            }
            .buttonStyle(.borderless)
            .help(l10n.settingsTooltip)
        }
    }

    private var dropZone: some View {
        VStack(spacing: 6) {
            if uploadManager.isUploading {
                ProgressView()
                    .controlSize(.small)
                Text(l10n.uploadingToR2)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: isDropTargeted ? "arrow.down.circle.fill" : "arrow.up.doc")
                    .font(.system(size: 22))
                    .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary)
                Text(l10n.dropZoneTitle)
                    .font(.system(size: 12.5, weight: .medium))
                Text("PNG · JPEG · WebP · GIF · SVG · HEIC")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 92)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isDropTargeted ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                    style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1, dash: [5, 4])
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture {
            if !uploadManager.isUploading {
                chooseFiles()
            }
        }
        .onDrop(of: [.fileURL, .png, .tiff, .image], isTargeted: $isDropTargeted) { providers in
            handleDropProviders(providers)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 8) {
            Button {
                uploadManager.uploadFromClipboard()
            } label: {
                Label(l10n.menuUploadClipboard, systemImage: "doc.on.clipboard")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(uploadManager.isUploading)

            Spacer()

            Picker(l10n.formatPickerLabel, selection: formatBinding) {
                ForEach(OutputFormat.allCases) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 170)
        }
    }

    private func statusBanner(text: String, isError: Bool) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(isError ? .orange : .green)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(isError ? .primary : .secondary)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                uploadManager.clearStatus()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill((isError ? Color.orange : Color.green).opacity(0.14))
        )
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(l10n.recentUploads)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(uploadManager.historyStore.items.count) / \(HistoryStore.maxItems)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if uploadManager.historyStore.items.isEmpty {
                VStack(spacing: 4) {
                    Spacer()
                    Text(l10n.noUploadsTitle)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(l10n.noUploadsSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(uploadManager.historyStore.items) { item in
                            HistoryRowView(
                                item: item,
                                outputFormat: uploadManager.config.outputFormat,
                                l10n: l10n,
                                referenceDate: referenceDate,
                                isDeleting: uploadManager.deletingItemIDs.contains(item.id),
                                onCopy: { uploadManager.copyHistoryItem(item) },
                                onDelete: { uploadManager.deleteHistoryItem(item) }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            uploadManager.handleDroppedURLs(panel.urls)
        }
    }

    private func handleDropProviders(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let resolvedURL: URL?
                    if let url = item as? URL {
                        resolvedURL = url
                    } else if let data = item as? Data {
                        resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                    } else {
                        resolvedURL = nil
                    }
                    guard let resolvedURL else { return }
                    Task { @MainActor in
                        uploadManager.handleDroppedURLs([resolvedURL])
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.png.identifier) {
                accepted = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.png.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in
                        uploadManager.handleDroppedData(data, fileExtension: "png")
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.tiff.identifier) {
                accepted = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.tiff.identifier) { data, _ in
                    guard let data,
                          let bitmap = NSBitmapImageRep(data: data),
                          let pngData = bitmap.representation(using: .png, properties: [:]) else {
                        return
                    }
                    Task { @MainActor in
                        uploadManager.handleDroppedData(pngData, fileExtension: "png")
                    }
                }
            }
        }
        return accepted
    }
}
