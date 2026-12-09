import AppKit
import MiniBoxCore
import SwiftUI

public struct SnapShotGalleryView: View {
    @Bindable var storage: SnapShotStorage
    let embedded: Bool
    let onNewCapture: () -> Void
    let onReannotate: (SavedScreenshot) -> Void

    @State private var searchText = ""
    @State private var selectedItem: SavedScreenshot?
    @State private var thumbnails: [String: NSImage] = [:]

    private var filteredItems: [SavedScreenshot] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return storage.items }
        return storage.items.filter { $0.filename.lowercased().contains(query) }
    }

    private let columns = [
        GridItem(.adaptive(minimum: 170, maximum: 220), spacing: 12)
    ]

    public init(
        storage: SnapShotStorage = .shared,
        embedded: Bool = false,
        onNewCapture: @escaping () -> Void,
        onReannotate: @escaping (SavedScreenshot) -> Void
    ) {
        self.storage = storage
        self.embedded = embedded
        self.onNewCapture = onNewCapture
        self.onReannotate = onReannotate
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(MiniBoxTheme.hairline).frame(height: 1)

            if storage.items.isEmpty {
                emptyState
            } else {
                HSplitView {
                    gridPane
                        .frame(minWidth: 320, idealWidth: 440)

                    if let selected = selectedItem ?? filteredItems.first {
                        inspectorPane(for: selected)
                            .frame(minWidth: 260, idealWidth: 300, maxWidth: 380)
                    }
                }
            }

            Rectangle().fill(MiniBoxTheme.hairline).frame(height: 1)
            footerBar
        }
        .frame(minWidth: embedded ? 520 : 780, minHeight: embedded ? 460 : 520)
        .onAppear {
            storage.reload()
            if selectedItem == nil {
                selectedItem = storage.items.first
            }
        }
        .onChange(of: storage.items) { _, newItems in
            if let current = selectedItem, !newItems.contains(where: { $0.id == current.id }) {
                selectedItem = newItems.first
            } else if selectedItem == nil {
                selectedItem = newItems.first
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Screenshots")
                    .font(.system(size: embedded ? 18 : 15, weight: .bold))
                    .tracking(-0.3)
                Text("\(storage.items.count) capture\(storage.items.count == 1 ? "" : "s")")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 11))
                TextField("Filter…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(width: 130)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(MiniBoxTheme.subtleFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
            )

            Button {
                storage.reload()
                thumbnails.removeAll()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 28, height: 26)
                    .background(RoundedRectangle(cornerRadius: 6.5).fill(MiniBoxTheme.subtleFill))
                    .overlay(RoundedRectangle(cornerRadius: 6.5).strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .help("Refresh folder")

            Button {
                onNewCapture()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Capture")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(MiniBoxTheme.accentGradient)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, embedded ? 26 : 12)
        .padding(.bottom, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "photo.stack")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)
            Text("No screenshots yet")
                .font(.system(size: 15, weight: .semibold))
            Text("Every capture you copy or pin is automatically saved to your library.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            Button {
                onNewCapture()
            } label: {
                Text("Take First Screenshot")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 7).fill(MiniBoxTheme.accentGradient))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var gridPane: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(filteredItems) { item in
                    thumbnailCard(item)
                }
            }
            .padding(16)
        }
    }

    private func thumbnailCard(_ item: SavedScreenshot) -> some View {
        let isSelected = (selectedItem?.id == item.id) || (selectedItem == nil && filteredItems.first?.id == item.id)

        return VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.black.opacity(0.22))

                if let thumb = thumbnail(for: item) {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .padding(4)
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 110)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.filename)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack {
                    Text(item.dimensionsLabel)
                        .font(.system(size: 10, design: .monospaced))
                    Spacer()
                    Text(item.createdAt, style: .relative)
                        .font(.system(size: 10))
                }
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 3)
        }
        .padding(7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? MiniBoxTheme.vermilion.opacity(0.08) : MiniBoxTheme.subtleFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isSelected ? MiniBoxTheme.vermilion : MiniBoxTheme.hairline,
                            lineWidth: isSelected ? 1.5 : 0.8
                        )
                )
        )
        .onTapGesture(count: 2) {
            copyItem(item)
        }
        .onTapGesture(count: 1) {
            selectedItem = item
        }
        .contextMenu {
            Button("Copy to Clipboard") { copyItem(item) }
            Button("Annotate Again") { onReannotate(item) }
            Button("Pin to Screen") { pinItem(item) }
            Divider()
            Button("Reveal in Finder") { storage.revealInFinder(item) }
            Button("Move to Trash", role: .destructive) { storage.delete(item) }
        }
    }

    private func inspectorPane(for item: SavedScreenshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.black.opacity(0.22))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
                    )

                if let full = NSImage(contentsOf: item.url) {
                    Image(nsImage: full)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .padding(8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 260)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.filename)
                    .font(.system(size: 12.5, weight: .semibold))
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 8) {
                    Text(item.dimensionsLabel)
                    Text("·")
                    Text(item.fileSizeLabel)
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }

            VStack(spacing: 8) {
                Button {
                    copyItem(item)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.on.doc.fill")
                            .font(.system(size: 11.5))
                        Text("Copy to Clipboard")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .fill(MiniBoxTheme.accentGradient)
                    )
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    inspectorSecondaryButton("Annotate", symbol: "pencil") {
                        onReannotate(item)
                    }
                    inspectorSecondaryButton("Pin", symbol: "pin") {
                        pinItem(item)
                    }
                }

                HStack(spacing: 8) {
                    inspectorSecondaryButton("Finder", symbol: "folder") {
                        storage.revealInFinder(item)
                    }
                    inspectorSecondaryButton("Trash", symbol: "trash", destructive: true) {
                        storage.delete(item)
                    }
                }
            }

            Spacer()
        }
        .padding(16)
        .background(MiniBoxTheme.canvasBackground)
    }

    private func inspectorSecondaryButton(
        _ title: String,
        symbol: String,
        destructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(destructive ? Color.red.opacity(0.9) : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(MiniBoxTheme.subtleFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(storage.folderURL.path)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button("Change…") {
                pickFolder()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)

            Button {
                storage.openFolderInFinder()
            } label: {
                HStack(spacing: 4) {
                    Text("Open in Finder")
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9.5, weight: .semibold))
                }
                .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private func thumbnail(for item: SavedScreenshot) -> NSImage? {
        if let cached = thumbnails[item.id] {
            return cached
        }
        if let loaded = storage.loadThumbnail(for: item) {
            Task { @MainActor in
                thumbnails[item.id] = loaded
            }
            return loaded
        }
        return nil
    }

    private func copyItem(_ item: SavedScreenshot) {
        guard let cg = storage.loadCGImage(for: item) else { return }
        ScreenCaptureService.copyToClipboard(cg)
        ToastHUD.shared.show(
            title: "Copied to Clipboard",
            subtitle: item.filename,
            symbolName: "doc.on.clipboard.fill",
            accent: MiniBoxTheme.signalGreen
        )
    }

    private func pinItem(_ item: SavedScreenshot) {
        guard let cg = storage.loadCGImage(for: item) else { return }
        let screen = NSScreen.main ?? NSScreen.screens.first
        let scale = screen?.backingScaleFactor ?? 2.0
        let w = min(CGFloat(cg.width) / scale, 800)
        let h = min(CGFloat(cg.height) / scale, 600)
        let visible = screen?.visibleFrame ?? NSRect(x: 100, y: 100, width: 1200, height: 800)
        let rect = NSRect(x: visible.midX - w / 2, y: visible.midY - h / 2, width: w, height: h)
        PinnedImageManager.shared.pin(image: cg, initialScreenRect: rect)
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = storage.folderURL
        if panel.runModal() == .OK, let url = panel.url {
            storage.setFolder(url)
            thumbnails.removeAll()
        }
    }
}
