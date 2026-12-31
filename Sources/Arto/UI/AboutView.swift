import AppKit
import SwiftUI

struct AboutView: View {
    @Bindable var uploadManager: UploadManager

    private var l10n: L10n {
        uploadManager.l10n
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 72, height: 72)

            Text("Arto")
                .font(.system(size: 20, weight: .bold))

            Text(AppInfo.displayVersion)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                )

            HStack(spacing: 10) {
                Button(l10n.githubButton) {
                    NSWorkspace.shared.open(AppInfo.repositoryURL)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(l10n.releasesButton) {
                    NSWorkspace.shared.open(AppInfo.releasesURL)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.top, 4)

            Text(AppInfo.copyright)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        }
        .padding(.top, 24)
        .padding(.bottom, 18)
        .padding(.horizontal, 18)
        .frame(width: 300, height: 230)
    }
}
