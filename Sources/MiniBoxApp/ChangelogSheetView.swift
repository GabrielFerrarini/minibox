import AppKit
import MiniBoxCore
import SwiftUI

@MainActor
struct ChangelogSheetView: View {
    @Bindable private var updater = MiniBoxUpdater.shared
    var onDismiss: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Rectangle()
                .fill(MiniBoxTheme.hairline)
                .frame(height: 1)

            contentArea
        }
        .frame(minWidth: 580, minHeight: 480)
        .background(MiniBoxTheme.canvasBackground)
        .task {
            await updater.loadChangelog(force: false)
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            MiniBoxLogoMark(size: 30)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("What's New in MiniBox")
                        .font(.system(size: 15, weight: .bold))
                        .tracking(-0.2)

                    Text("Installed \(updater.currentVersion.displayTag)")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(MiniBoxTheme.vermilion)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(MiniBoxTheme.vermilion.opacity(0.12)))
                }

                Text(statusSummaryLine)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 10)

            if let release = updater.state.availableRelease, !updater.state.isBusy {
                MiniAppActionButton(
                    "Update to \(release.version.displayTag)",
                    symbolName: "arrow.down.circle.fill",
                    variant: .primary,
                    size: .compact
                ) {
                    updater.downloadAndInstallUpdate()
                }
            }

            MiniAppIconButton(
                symbolName: "arrow.clockwise",
                help: "Check for updates & refresh changelog",
                size: 28
            ) {
                Task {
                    await updater.checkForUpdates(userInitiated: true)
                    await updater.loadChangelog(force: true)
                }
            }
            .disabled(updater.isLoadingChangelog || updater.state.isBusy)

            MiniAppActionButton(
                "GitHub",
                symbolName: "arrow.up.right",
                variant: .ghost,
                size: .compact
            ) {
                updater.openReleasePage()
            }

            if let onDismiss {
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(MiniBoxTheme.subtleFill.opacity(0.65))
    }

    private var statusSummaryLine: String {
        switch updater.state {
        case .available(let release):
            return "Update \(release.version.displayTag) is ready · Auto-checks every 30 minutes"
        case .downloading(let release, let progress, _, _):
            return "Downloading \(release.version.displayTag)… \(Int((progress * 100).rounded()))%"
        case .verifying(let release):
            return "Verifying SHA-256 checksum for \(release.version.displayTag)…"
        case .installing(let release), .readyToRelaunch(let release):
            return "Installing \(release.version.displayTag) and relaunching…"
        case .checking:
            return "Checking GitHub Releases…"
        case .upToDate(_, let checkedAt):
            let rel = RelativeDateTimeFormatter().localizedString(for: checkedAt, relativeTo: Date())
            return "Up to date · Checked \(rel) · Auto-checks every 30 minutes"
        default:
            return "Release history & changelog · Auto-checks every 30 minutes"
        }
    }

    // MARK: - Release Timeline

    @ViewBuilder
    private var contentArea: some View {
        if updater.isLoadingChangelog && updater.releaseHistory.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text("Loading release history…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if updater.releaseHistory.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
                Text(updater.changelogError ?? "No release notes loaded yet.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                MiniAppActionButton("Retry", symbolName: "arrow.clockwise", variant: .secondary, size: .compact) {
                    Task { await updater.loadChangelog(force: true) }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(updater.releaseHistory, id: \.tagName) { release in
                        releaseCard(release)
                    }
                }
                .padding(18)
            }
        }
    }

    private func releaseCard(_ release: MiniBoxReleaseInfo) -> some View {
        let isInstalled = release.version == updater.currentVersion
        let isNewer = release.version > updater.currentVersion
        let isLatest = updater.releaseHistory.first?.tagName == release.tagName

        return MiniAppSurface(
            cornerRadius: MiniBoxTheme.radiusMD,
            padding: 14,
            elevated: isNewer || isInstalled,
            highlighted: isNewer
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Text(release.version.displayTag)
                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))

                    if isLatest {
                        badge("Latest", color: MiniBoxTheme.signalGreen)
                    }
                    if isInstalled {
                        badge("Installed", color: MiniBoxTheme.vermilion)
                    } else if isNewer {
                        badge("New", color: MiniBoxTheme.signalGreen)
                    }

                    Spacer()

                    if let date = release.publishedAt {
                        Text(date.formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        NSWorkspace.shared.open(release.htmlURL)
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Open \(release.tagName) on GitHub")
                }

                let lines = formattedChangelogLines(release.releaseNotes)
                if lines.isEmpty {
                    Text("Maintenance release — click the GitHub link above to inspect the full commit diff.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            if line.hasPrefix("- ") {
                                HStack(alignment: .top, spacing: 7) {
                                    Circle()
                                        .fill(isNewer ? MiniBoxTheme.signalGreen : Color.secondary.opacity(0.6))
                                        .frame(width: 4.5, height: 4.5)
                                        .padding(.top, 5.5)
                                    Text(String(line.dropFirst(2)))
                                        .font(.system(size: 12))
                                        .foregroundStyle(.primary.opacity(0.9))
                                        .textSelection(.enabled)
                                }
                            } else {
                                Text(line)
                                    .font(.system(size: 11.5, weight: line.hasPrefix("What's Changed") ? .semibold : .regular))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.14)))
    }

    private func formattedChangelogLines(_ notes: String) -> [String] {
        notes
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { line in
                if line.hasPrefix("* ") || line.hasPrefix("• ") {
                    return "- " + String(line.dropFirst(2))
                }
                if line.hasPrefix("## ") {
                    return String(line.dropFirst(3))
                }
                if line.hasPrefix("### ") {
                    return String(line.dropFirst(4))
                }
                return line
            }
    }
}
