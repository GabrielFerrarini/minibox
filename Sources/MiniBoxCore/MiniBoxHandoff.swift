import Foundation

public struct ImageHandoffPayload: Sendable {
    public let pngData: Data
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let sourceName: String
    public let initialInstruction: String?

    public init(
        pngData: Data,
        pixelWidth: Int,
        pixelHeight: Int,
        sourceName: String,
        initialInstruction: String? = nil
    ) {
        self.pngData = pngData
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.sourceName = sourceName
        self.initialInstruction = initialInstruction
    }
}

public struct TextDigestPayload: Sendable {
    public let text: String
    public let sourceName: String

    public init(text: String, sourceName: String) {
        self.text = text
        self.sourceName = sourceName
    }
}

/// Decoupled cross-mini-app handoff bus living in `MiniBoxCore`.
/// Keeps `*Tool` modules 100% isolated (Rule R01) while enabling seamless workflows
/// such as SnapShot → Prism Vision and Prism/Selection → Digest Queue.
@MainActor
public final class MiniBoxHandoff {
    public static let shared = MiniBoxHandoff()

    public var onImageForAnalysis: (@MainActor (ImageHandoffPayload) -> Void)?
    public var onTextForDigest: (@MainActor (TextDigestPayload) -> Void)?

    private init() {}

    public var canAnalyzeImages: Bool {
        onImageForAnalysis != nil
    }

    public var canQueueDigest: Bool {
        onTextForDigest != nil
    }

    @discardableResult
    public func sendImageForAnalysis(_ payload: ImageHandoffPayload) -> Bool {
        guard let handler = onImageForAnalysis else { return false }
        handler(payload)
        return true
    }

    @discardableResult
    public func sendTextForDigest(_ payload: TextDigestPayload) -> Bool {
        guard let handler = onTextForDigest else { return false }
        handler(payload)
        return true
    }
}
