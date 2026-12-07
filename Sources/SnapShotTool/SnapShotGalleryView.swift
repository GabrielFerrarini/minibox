import AppKit
import MiniBoxCore
import SwiftUI

public struct SnapShotGalleryView: View {
    @Bindable var storage: SnapShotStorage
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
        GridItem(.adaptive(minimum: 185, maximum: 240), spacing: 14)
    ]

    public init(
        storage: SnapShotStorage = .shared,
        onNewCapture: @escaping () -> Void,
        onReannotate: @escaping (SavedScreenshot) -> Void
    ) {
        self.storage = storage
        self.onNewCapture = onNewCapture
        self.onReannotate = onReannotate
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if storage.items.isEmpty {
                emptyState
            } else {
                HSplitView {
                    gridPane
                        .frame(minWidth: 420, idealWidth: 520)

                    if let selected = selectedItem ?? filteredItems.first {
                        inspectorPane(for: selected)
                            .frame(minWidth: 300, idealWidth: 340, maxWidth: 440)
                    }
                }
            }

            Divider()
            footerBar
        }
        .frame(minWidth: 780, minHeight: 520)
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
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "photo.stack.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(red: 1.0, green: 0.34, blue: 0.25))
                VStack(alignment: .leading, spacing: 1) {
                    Text("SnapShot Gallery")
                        .font(.system(size: 15, weight: .bold))
                    Text("\(storage.items.count) screenshot\(storage.items.count == 1 ? "" : "s") saved")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                TextField("Filter filename…", text: $searchText)
                    .textFieldStyle(.plain)
                    .frame(width: 150)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.12)))

            Button {
                storage.reload()
                thumbnails.removeAll()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .help("Refresh folder")

            Button {
                storage.openFolderInFinder()
            } label: {
                Label("Open Folder", systemImage: "folder")
            }
            .buttonStyle(.bordered)

            Button {
                onNewCapture()
            } label: {
                Label("New Capture", systemImage: "camera.viewfinder")
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 1.0, green: 0.34, blue: 0.25))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("No screenshots yet")
                .font(.title3.weight(.semibold))
            Text("Every capture you copy or pin is automatically saved to:\n\(storage.folderURL.path)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button {
                onNewCapture()
            } label: {
                Label("Take First Screenshot", systemImage: "camera.viewfinder")
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 1.0, green: 0.34, blue: 0.25))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var gridPane: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(filteredItems) { item in
                    thumbnailCard(item)
                }
            }
            .padding(16)
        }
    }

    private func thumbnailCard(_ item: SavedScreenshot) -> some View {
        let isSelected = (selectedItem?.id == item.id) || (selectedItem == nil && filteredItems.first?.id == item.id)

        return VStack(alignment: .leading, spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.black.opacity(0.28))

                if let thumb = thumbnail(for: item) {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(4)
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 122)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.filename)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack {
                    Text(item.dimensionsLabel)
                    Spacer()
                    Text(item.createdAt, style: .relative)
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color(red: 1.0, green: 0.34, blue: 0.25) : Color.secondary.opacity(0.18),
                            lineWidth: isSelected ? 2 : 1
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
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.24))

                if let full = NSImage(contentsOf: item.url) {
                    Image(nsImage: full)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 280)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.filename)
                    .font(.system(size: 13.5, weight: .bold))
                    .textSelection(.enabled)
                Text("\(item.dimensionsLabel) px  •  \(item.fileSizeLabel)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 8) {
                Button {
                    copyItem(item)
                } label: {
                    Label("Copy to Clipboard", systemImage: "doc.on.doc.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.large)

                HStack(spacing: 8) {
                    Button {
                        onReannotate(item)
                    } label: {
                        Label("Annotate", systemImage: "pencil.tip.crop.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        pinItem(item)
                    } label: {
                        Label("Pin", systemImage: "pin.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 8) {
                    Button {
                        storage.revealInFinder(item)
                    } label: {
                        Label("Finder", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        storage.delete(item)
                    } label: {
                        Label("Trash", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }

            Spacer()
        }
        .padding(16)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(storage.folderURL.path)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button("Change Folder…") {
                pickFolder()
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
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
            accent: .green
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
