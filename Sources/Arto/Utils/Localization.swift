import Foundation

enum ResolvedLanguage: Sendable, Equatable {
    case zhHans
    case en
}

enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case system
    case zhHans = "zh-Hans"
    case en

    var id: String { rawValue }

    var resolved: ResolvedLanguage {
        switch self {
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return preferred.hasPrefix("zh") ? .zhHans : .en
        case .zhHans:
            return .zhHans
        case .en:
            return .en
        }
    }

    func displayName(in resolved: ResolvedLanguage) -> String {
        switch self {
        case .system:
            return resolved == .zhHans ? "跟随系统" : "Follow System"
        case .zhHans:
            return "简体中文"
        case .en:
            return "English"
        }
    }
}

struct L10n: Sendable {
    let language: ResolvedLanguage

    init(language: AppLanguage) {
        self.language = language.resolved
    }

    init(resolved: ResolvedLanguage) {
        self.language = resolved
    }

    private func t(zh: String, en: String) -> String {
        language == .zhHans ? zh : en
    }

    // MARK: - App & Status Bar
    var statusTooltip: String {
        t(zh: "Arto — 拖拽图片至此即可上传到 Cloudflare R2", en: "Arto — Drop images to upload to Cloudflare R2")
    }
    var menuUploadClipboard: String {
        t(zh: "上传剪贴板", en: "Upload Clipboard")
    }
    var menuSettings: String {
        t(zh: "设置…", en: "Settings…")
    }
    var menuAbout: String {
        t(zh: "关于 Arto", en: "About Arto")
    }
    var menuQuit: String {
        t(zh: "退出 Arto", en: "Quit Arto")
    }
    var settingsWindowTitle: String {
        t(zh: "Arto 设置", en: "Arto Settings")
    }
    var aboutWindowTitle: String {
        t(zh: "关于 Arto", en: "About Arto")
    }
    var githubButton: String { "GitHub" }
    var releasesButton: String {
        t(zh: "版本发布", en: "Releases")
    }

    // MARK: - Popover
    var configureR2: String {
        t(zh: "配置 R2", en: "Configure R2")
    }
    var settingsTooltip: String {
        t(zh: "设置 (⌘,)", en: "Settings (⌘,)")
    }
    var uploadingToR2: String {
        t(zh: "正在上传至 Cloudflare R2…", en: "Uploading to Cloudflare R2…")
    }
    var dropZoneTitle: String {
        t(zh: "拖拽图片到此处，或点击选择文件", en: "Drop images here or click to browse")
    }
    var formatPickerLabel: String {
        t(zh: "格式", en: "Format")
    }
    var recentUploads: String {
        t(zh: "最近上传", en: "Recent Uploads")
    }
    var noUploadsTitle: String {
        t(zh: "暂无上传记录", en: "No uploads yet")
    }
    var noUploadsSubtitle: String {
        t(zh: "将图片拖到菜单栏图标上，或点击「上传剪贴板」。", en: "Drop an image onto the menubar icon or click Upload Clipboard.")
    }

    // MARK: - History Row
    var copiedBadge: String {
        t(zh: "已复制", en: "Copied")
    }
    func copyTooltip(formatName: String, formatted: String) -> String {
        t(zh: "复制 \(formatName)：\(formatted)", en: "Copy \(formatName): \(formatted)")
    }
    var deleteTooltip: String {
        t(zh: "从 R2 删除对象并移除记录", en: "Delete object from R2 and remove from history")
    }

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    func relativeTime(from date: Date, now: Date = Date()) -> String {
        let elapsed = max(0, now.timeIntervalSince(date))
        if elapsed < 60 {
            return t(zh: "刚刚", en: "Just now")
        }
        if elapsed < 3600 {
            let minutes = Int(elapsed / 60)
            return t(zh: "\(minutes) 分钟前", en: "\(minutes)m ago")
        }
        if elapsed < 86400 {
            let hours = Int(elapsed / 3600)
            return t(zh: "\(hours) 小时前", en: "\(hours)h ago")
        }
        if elapsed < 7 * 86400 {
            let days = Int(elapsed / 86400)
            return t(zh: "\(days) 天前", en: "\(days)d ago")
        }
        return Self.shortDateFormatter.string(from: date)
    }

    // MARK: - Settings
    var sectionR2: String { "Cloudflare R2" }
    var accountId: String { "Account ID" }
    var bucketName: String {
        t(zh: "Bucket 名称", en: "Bucket Name")
    }
    var customDomain: String {
        t(zh: "自定义域名（如 https://img.example.com）", en: "Custom Domain (e.g. https://img.example.com)")
    }
    var pathPrefix: String {
        t(zh: "路径前缀（可选）", en: "Path Prefix (optional)")
    }
    var accessKeyId: String { "Access Key ID" }
    var secretAccessKey: String { "Secret Access Key" }
    var testConnection: String {
        t(zh: "测试连接", en: "Test Connection")
    }
    var testingConnection: String {
        t(zh: "测试中…", en: "Testing…")
    }
    var storedInKeychain: String {
        t(zh: "密钥安全存储于钥匙串", en: "Stored in Keychain")
    }

    var sectionImageOptimization: String {
        t(zh: "图片优化", en: "Image Optimization")
    }
    var cwebpEncoder: String {
        t(zh: "cwebp 编码器", en: "cwebp Encoder")
    }
    var cwebpNotFound: String {
        t(zh: "未找到（将降级为 PNG/JPEG）", en: "Not found (PNG/JPEG fallback)")
    }
    var convertToWebP: String {
        t(zh: "转换为 WebP 格式", en: "Convert images to WebP")
    }
    var webpQuality: String {
        t(zh: "WebP 质量", en: "WebP Quality")
    }
    var maxDimension: String {
        t(zh: "最大边长", en: "Max Dimension")
    }

    var sectionOutputSystem: String {
        t(zh: "输出与系统", en: "Output & System")
    }
    var sectionCLI: String {
        t(zh: "命令行工具", en: "Command Line Tool")
    }
    var cliPathLabel: String {
        t(zh: "CLI 路径", en: "CLI Path")
    }
    var cliStatusInstalled: String {
        t(zh: "已安装", en: "Installed")
    }
    var cliStatusNotInstalled: String {
        t(zh: "未安装", en: "Not installed")
    }
    var cliStatusPointingElsewhere: String {
        t(zh: "指向其他路径", en: "Points elsewhere")
    }
    var cliStatusConflict: String {
        t(zh: "路径冲突", en: "Path conflict")
    }
    func cliInstallButton(directory: String) -> String {
        t(zh: "添加到 \(directory)", en: "Install to \(directory)")
    }
    var cliUpdateButton: String {
        t(zh: "更新链接", en: "Update Symlink")
    }
    func cliRemoveButton(directory: String) -> String {
        t(zh: "从 \(directory) 移除", en: "Remove from \(directory)")
    }
    func cliInstallSuccess(_ path: String) -> String {
        t(zh: "已安装 CLI：\(path)", en: "Installed CLI at \(path)")
    }
    func cliRemoveSuccess(_ paths: [String]) -> String {
        let joinedZh = paths.joined(separator: "、")
        let joinedEn = paths.joined(separator: ", ")
        return t(zh: "已移除 CLI：\(joinedZh)", en: "Removed CLI: \(joinedEn)")
    }
    var cliCancelled: String {
        t(zh: "已取消操作。", en: "Operation cancelled.")
    }
    var cliDevPathHint: String {
        t(
            zh: "当前运行于非 /Applications 路径，执行 just install 后可点击「更新链接」。",
            en: "Running outside /Applications. Click Update Symlink after running just install."
        )
    }
    func cliConflictHint(_ path: String) -> String {
        t(
            zh: "\(path) 已存在非 Arto 文件，为安全起见未做修改。",
            en: "A non-Arto file already exists at \(path); left untouched for safety."
        )
    }
    var cliUsageHint: String {
        t(
            zh: "终端用法：arto upload <图片> · arto clipboard · arto --help",
            en: "Usage: arto upload <image> · arto clipboard · arto --help"
        )
    }
    func cliCurrentTarget(_ path: String) -> String {
        t(zh: "当前指向：\(path)", en: "Current target: \(path)")
    }
    var languageLabel: String {
        t(zh: "界面语言", en: "Language")
    }
    var defaultOutputFormat: String {
        t(zh: "默认输出格式", en: "Default Output Format")
    }
    var launchAtLogin: String {
        t(zh: "开机自动启动", en: "Launch at Login")
    }
    var saveHint: String {
        t(zh: "保存后立即生效。", en: "Changes apply immediately after saving.")
    }
    var saveSettings: String {
        t(zh: "保存设置", en: "Save Settings")
    }
    var saved: String {
        t(zh: "已保存。", en: "Saved.")
    }
    func launchAtLoginFailed(_ detail: String) -> String {
        t(zh: "开机自启设置失败：\(detail)", en: "Launch at Login failed: \(detail)")
    }

    // MARK: - UploadManager & Notifications
    var settingsSaved: String {
        t(zh: "设置已保存。", en: "Settings saved.")
    }
    var testConnectionSucceeded: String {
        t(zh: "连接成功（.arto-probe PUT + DELETE 通过）。", en: "Connection succeeded (.arto-probe PUT + DELETE passed).")
    }
    var noSupportedImages: String {
        t(zh: "未找到受支持的图片文件。", en: "No supported image files found.")
    }
    var couldNotReadImage: String {
        t(zh: "无法读取所选图片文件。", en: "Could not read the selected image file.")
    }
    var droppedDataEmpty: String {
        t(zh: "拖入的图片数据为空。", en: "Dropped image data is empty.")
    }
    var clipboardNoImage: String {
        t(zh: "剪贴板中没有图片或图片文件。", en: "Clipboard does not contain an image or image file.")
    }
    func copiedFormatLink(_ formatName: String) -> String {
        t(zh: "已复制 \(formatName) 链接。", en: "Copied \(formatName) link.")
    }
    func deletedObject(_ key: String) -> String {
        t(zh: "已删除 \(key)。", en: "Deleted \(key).")
    }
    func deleteFailed(_ detail: String) -> String {
        t(zh: "删除失败：\(detail)", en: "Delete failed: \(detail)")
    }
    var uploadAlreadyInProgress: String {
        t(zh: "已有上传任务正在进行中。", en: "Another upload is already in progress.")
    }
    var notifyConfigureR2: String {
        t(zh: "请先在设置中配置 Cloudflare R2。", en: "Please configure R2 settings before uploading.")
    }
    var notifyAddCredentials: String {
        t(zh: "请先在设置中添加 R2 访问密钥。", en: "Please add your R2 credentials in Settings.")
    }
    var processingAndUploading: String {
        t(zh: "正在处理并上传…", en: "Processing & uploading…")
    }
    func uploadingMultiple(_ count: Int) -> String {
        t(zh: "正在上传 \(count) 张图片…", en: "Uploading \(count) images…")
    }
    func uploadedSingleStatus(_ formatName: String) -> String {
        t(zh: "已上传并复制 \(formatName) 链接。", en: "Uploaded & copied \(formatName) link.")
    }
    func uploadedMultipleStatus(_ count: Int) -> String {
        t(zh: "已上传 \(count) 张图片并复制链接。", en: "Uploaded \(count) images & copied links.")
    }
    var notifyUploadedTitle: String {
        t(zh: "已上传至 R2", en: "Uploaded to R2")
    }
    func notifyUploadedSingleBody(_ key: String) -> String {
        t(zh: "\(key) 已复制到剪贴板。", en: "\(key) copied to clipboard.")
    }
    func notifyUploadedMultipleTitle(_ count: Int) -> String {
        t(zh: "已上传 \(count) 张图片至 R2", en: "Uploaded \(count) images to R2")
    }
    var notifyUploadedMultipleBody: String {
        t(zh: "格式化链接已复制到剪贴板。", en: "Formatted links copied to clipboard.")
    }
    var notifyUploadFailedTitle: String {
        t(zh: "上传失败", en: "Upload failed")
    }
}
