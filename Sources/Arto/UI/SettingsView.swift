import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var uploadManager: UploadManager

    @State private var accountId = ""
    @State private var bucket = ""
    @State private var customDomain = ""
    @State private var pathPrefix = ""
    @State private var accessKeyId = ""
    @State private var secretAccessKey = ""
    @State private var maxDimension = 2048
    @State private var enableWebP = true
    @State private var webpQuality = 82
    @State private var outputFormat: OutputFormat = .markdown
    @State private var language: AppLanguage = .system
    @State private var launchAtLogin = false
    @State private var cliStatus: CLIInstallStatus = CLIInstaller().status()
    @State private var cliWatcher = CLIPathWatcher()
    @State private var isUpdatingCLI = false
    @State private var cliMessage: String?
    @State private var cliError: String?
    @State private var saveMessage: String?
    @State private var saveError: String?

    private let cliInstaller = CLIInstaller()

    private var l10n: L10n {
        L10n(language: language)
    }

    private var cliDirectory: String {
        URL(fileURLWithPath: cliStatus.linkPath).deletingLastPathComponent().path
    }

    private var cwebpPath: String? {
        uploadManager.cwebpPath
    }

    private var draftConfig: R2Config {
        R2Config(
            accountId: accountId,
            bucket: bucket,
            customDomain: customDomain,
            pathPrefix: pathPrefix,
            maxDimension: maxDimension,
            enableWebP: enableWebP,
            webpQuality: webpQuality,
            outputFormat: outputFormat,
            language: language
        )
    }

    private var draftCredentials: R2Credentials {
        R2Credentials(
            accessKeyId: accessKeyId,
            secretAccessKey: secretAccessKey
        )
    }

    var body: some View {
        Form {
            Section(l10n.sectionR2) {
                TextField(l10n.accountId, text: $accountId)
                    .textContentType(.none)
                TextField(l10n.bucketName, text: $bucket)
                TextField(l10n.customDomain, text: $customDomain)
                TextField(l10n.pathPrefix, text: $pathPrefix)
                TextField(l10n.accessKeyId, text: $accessKeyId)
                SecureField(l10n.secretAccessKey, text: $secretAccessKey)

                HStack {
                    Button {
                        Task {
                            await uploadManager.testConnection(
                                config: draftConfig,
                                credentials: draftCredentials
                            )
                        }
                    } label: {
                        if uploadManager.isTestingConnection {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(l10n.testingConnection)
                            }
                        } else {
                            Text(l10n.testConnection)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(uploadManager.isTestingConnection)

                    Spacer()

                    Text(l10n.storedInKeychain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if let testMessage = uploadManager.testResultMessage, let succeeded = uploadManager.testSucceeded {
                    Label(testMessage, systemImage: succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(succeeded ? .green : .red)
                }
            }

            Section(l10n.sectionImageOptimization) {
                HStack {
                    Text(l10n.cwebpEncoder)
                    Spacer()
                    if let cwebpPath {
                        Label(cwebpPath, systemImage: "checkmark.seal.fill")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.green)
                    } else {
                        Label(l10n.cwebpNotFound, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.orange)
                    }
                }

                Toggle(l10n.convertToWebP, isOn: $enableWebP)

                HStack {
                    Text(l10n.webpQuality)
                    Slider(
                        value: Binding(
                            get: { Double(webpQuality) },
                            set: { webpQuality = Int($0.rounded()) }
                        ),
                        in: 40...100,
                        step: 1
                    )
                    Text("\(webpQuality)")
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 30, alignment: .trailing)
                }
                .disabled(!enableWebP || cwebpPath == nil)

                Stepper(value: $maxDimension, in: 512...8192, step: 256) {
                    HStack {
                        Text(l10n.maxDimension)
                        Spacer()
                        Text("\(String(maxDimension)) px")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section(l10n.sectionCLI) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.cliPathLabel)
                        Text(cliStatus.linkPath)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    cliStatusBadge
                }

                if case .pointingElsewhere(_, let currentDestination, _) = cliStatus {
                    Text(l10n.cliCurrentTarget(currentDestination))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }

                HStack(spacing: 8) {
                    cliActionButtons

                    if isUpdatingCLI {
                        ProgressView()
                            .controlSize(.small)
                    }

                    Spacer()
                }

                if let cliError {
                    Text(cliError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.red)
                } else if let cliMessage {
                    Text(cliMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.green)
                }

                if case .conflict(let conflictPath) = cliStatus {
                    Text(l10n.cliConflictHint(conflictPath))
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                } else if !cliInstaller.isRunningFromApplications {
                    Text(l10n.cliDevPathHint)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Text(l10n.cliUsageHint)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            Section(l10n.sectionOutputSystem) {
                Picker(l10n.languageLabel, selection: $language) {
                    ForEach(AppLanguage.allCases) { option in
                        Text(option.displayName(in: l10n.language)).tag(option)
                    }
                }
                .onChange(of: language) { _, newValue in
                    uploadManager.updateLanguage(newValue)
                }

                Picker(l10n.defaultOutputFormat, selection: $outputFormat) {
                    ForEach(OutputFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }

                Toggle(l10n.launchAtLogin, isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        updateLaunchAtLogin(enabled)
                    }
            }

            Section {
                HStack {
                    if let saveError {
                        Text(saveError)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.red)
                    } else if let saveMessage {
                        Text(saveMessage)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.green)
                    } else {
                        Text(l10n.saveHint)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button(l10n.saveSettings) {
                        save()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 620)
        .onAppear {
            loadCurrentValues()
            startCLIWatcher()
        }
        .onDisappear {
            cliWatcher.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !isUpdatingCLI {
                cliStatus = cliInstaller.status()
            }
        }
    }

    @ViewBuilder
    private var cliStatusBadge: some View {
        switch cliStatus {
        case .installed:
            Label(l10n.cliStatusInstalled, systemImage: "checkmark.seal.fill")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.green)
        case .notInstalled:
            Label(l10n.cliStatusNotInstalled, systemImage: "circle.dashed")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
        case .pointingElsewhere:
            Label(l10n.cliStatusPointingElsewhere, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.orange)
        case .conflict:
            Label(l10n.cliStatusConflict, systemImage: "xmark.octagon.fill")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.red)
        }
    }

    @ViewBuilder
    private var cliActionButtons: some View {
        switch cliStatus {
        case .notInstalled:
            Button(l10n.cliInstallButton(directory: cliDirectory)) {
                runCLIAction(isInstall: true)
            }
            .buttonStyle(.bordered)
            .disabled(isUpdatingCLI)
        case .installed:
            Button(l10n.cliRemoveButton(directory: cliDirectory), role: .destructive) {
                runCLIAction(isInstall: false)
            }
            .buttonStyle(.bordered)
            .disabled(isUpdatingCLI)
        case .pointingElsewhere:
            Button(l10n.cliUpdateButton) {
                runCLIAction(isInstall: true)
            }
            .buttonStyle(.bordered)
            .disabled(isUpdatingCLI)

            Button(l10n.cliRemoveButton(directory: cliDirectory), role: .destructive) {
                runCLIAction(isInstall: false)
            }
            .buttonStyle(.bordered)
            .disabled(isUpdatingCLI)
        case .conflict:
            EmptyView()
        }
    }

    private func startCLIWatcher() {
        let installer = cliInstaller
        cliWatcher.start(watchingPaths: installer.searchPaths) {
            if !isUpdatingCLI {
                cliStatus = installer.status()
            }
        }
    }

    private func runCLIAction(isInstall: Bool) {
        isUpdatingCLI = true
        cliMessage = nil
        cliError = nil
        let installer = cliInstaller

        Task {
            defer {
                cliStatus = installer.status()
                isUpdatingCLI = false
            }
            do {
                if isInstall {
                    let installedPath = try await Task.detached(priority: .userInitiated) {
                        try installer.installOrUpdate()
                    }.value
                    cliMessage = l10n.cliInstallSuccess(installedPath)
                } else {
                    let removedPaths = try await Task.detached(priority: .userInitiated) {
                        try installer.remove()
                    }.value
                    if !removedPaths.isEmpty {
                        cliMessage = l10n.cliRemoveSuccess(removedPaths)
                    }
                }
            } catch CLIInstallerError.cancelled {
                cliError = l10n.cliCancelled
            } catch CLIInstallerError.conflict(let conflictPath) {
                cliError = l10n.cliConflictHint(conflictPath)
            } catch {
                cliError = error.localizedDescription
            }
        }
    }

    private func loadCurrentValues() {
        let cfg = uploadManager.config
        accountId = cfg.accountId
        bucket = cfg.bucket
        customDomain = cfg.customDomain
        pathPrefix = cfg.pathPrefix
        maxDimension = cfg.maxDimension
        enableWebP = cfg.enableWebP
        webpQuality = cfg.webpQuality
        outputFormat = cfg.outputFormat
        language = cfg.language

        accessKeyId = uploadManager.credentials.accessKeyId
        secretAccessKey = uploadManager.credentials.secretAccessKey

        launchAtLogin = SMAppService.mainApp.status == .enabled
        cliStatus = cliInstaller.status()
    }

    private func save() {
        saveError = nil
        saveMessage = nil
        do {
            try uploadManager.saveSettings(config: draftConfig, credentials: draftCredentials)
            saveMessage = l10n.saved
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        saveError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            saveError = l10n.launchAtLoginFailed(error.localizedDescription)
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
