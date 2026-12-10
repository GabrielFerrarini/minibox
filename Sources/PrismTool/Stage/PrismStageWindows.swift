import AppKit
import MiniBoxCore
import QuartzCore
import SwiftUI

// MARK: - 3D Transform Math

public enum PrismStageTransform {
    /// Builds the card transform: scale → pitch → yaw → translate → perspective (`m34 = -1/900`).
    /// Returns the exact identity when flat so text stays razor-sharp at rest / on hover.
    public static func make(
        yawDegrees: Double,
        pitchDegrees: Double,
        scale: Double = 1,
        translateZ: Double = 0,
        translateY: Double = 0
    ) -> CATransform3D {
        if yawDegrees == 0, pitchDegrees == 0, scale == 1, translateZ == 0, translateY == 0 {
            return CATransform3DIdentity
        }
        var t = CATransform3DIdentity
        t.m34 = -1.0 / PrismStageMetrics.perspectiveDistance
        t = CATransform3DTranslate(t, 0, CGFloat(translateY), CGFloat(translateZ))
        t = CATransform3DRotate(t, CGFloat(yawDegrees * .pi / 180), 0, 1, 0)
        // Positive pitch = top edge recedes (y-up layer space ⇒ negative rotation about X).
        t = CATransform3DRotate(t, CGFloat(-pitchDegrees * .pi / 180), 1, 0, 0)
        t = CATransform3DScale(t, CGFloat(scale), CGFloat(scale), 1)
        return t
    }

    /// Projects a centered point through a transform (y-up space, origin at the card center).
    public static func project(_ point: CGPoint, through t: CATransform3D) -> CGPoint {
        let x = point.x
        let y = point.y
        let px = x * t.m11 + y * t.m21 + t.m41
        let py = x * t.m12 + y * t.m22 + t.m42
        let pw = x * t.m14 + y * t.m24 + t.m44
        guard abs(pw) > 1e-6 else { return point }
        return CGPoint(x: px / pw, y: py / pw)
    }

    /// Insets (left, bottom, right, top) of the largest axis-aligned rect fully covered by the
    /// projected card — keeps the untransformed behind-window blur hidden beneath the tilted glass.
    public static func coveredInsets(size: CGSize, transform t: CATransform3D) -> NSEdgeInsets {
        let hw = size.width / 2
        let hh = size.height / 2
        let lt = project(CGPoint(x: -hw, y: hh), through: t)
        let lb = project(CGPoint(x: -hw, y: -hh), through: t)
        let rt = project(CGPoint(x: hw, y: hh), through: t)
        let rb = project(CGPoint(x: hw, y: -hh), through: t)
        let left = max(0, max(lt.x, lb.x) + hw)
        let right = max(0, hw - min(rt.x, rb.x))
        let bottom = max(0, max(lb.y, rb.y) + hh)
        let top = max(0, hh - min(lt.y, rt.y))
        return NSEdgeInsets(top: top, left: left, bottom: bottom, right: right)
    }
}

// MARK: - Panel

final class PrismStagePanel: NSPanel {
    var role: PrismStagePanelRole?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc is routed through the Stage key monitor (lock-aware); never beep.
    override func cancelOperation(_ sender: Any?) {}
}

final class PrismStageHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Plain non-flipped layer-backed view whose layer carries the 3D transform (anchor kept centered).
final class PrismStageTiltView: NSView {
    override var isFlipped: Bool { false }
}

// MARK: - 3D Card Container

@MainActor
final class PrismStageCardContainerView: NSView {
    var onHoverChanged: ((Bool) -> Void)?

    private let blurView = NSVisualEffectView()
    private let tiltView = PrismStageTiltView()
    private let hostingView: PrismStageHostingView<PrismStagePanelRootView>
    private var trackingArea: NSTrackingArea?

    private(set) var restYaw: Double = 0
    private(set) var restPitch: Double = 0
    private(set) var isHovered = false
    var reduceMotion = false

    private var pad: CGFloat { PrismStageMetrics.windowPadding }

    init(frame: NSRect, rootView: PrismStagePanelRootView) {
        hostingView = PrismStageHostingView(rootView: rootView)
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        blurView.material = .hudWindow
        blurView.blendingMode = .behindWindow
        blurView.state = .active
        blurView.wantsLayer = true
        blurView.maskImage = Self.roundedMask(radius: PrismStageMetrics.cornerRadius - 2)
        addSubview(blurView)

        tiltView.wantsLayer = true
        tiltView.layer?.allowsEdgeAntialiasing = true
        tiltView.layer?.isDoubleSided = false
        addSubview(tiltView)

        hostingView.sizingOptions = []
        hostingView.frame = NSRect(origin: .zero, size: frame.size)
        hostingView.autoresizingMask = [.width, .height]
        tiltView.addSubview(hostingView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { false }

    override func layout() {
        super.layout()
        tiltView.frame = bounds
        recenterTiltAnchor()
        blurView.frame = blurFrame(for: currentTargetTransform())
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds.insetBy(dx: pad, dy: pad),
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard !isHovered else { return }
        isHovered = true
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        guard isHovered else { return }
        isHovered = false
        onHoverChanged?(false)
    }

    // MARK: Transform targets

    var restTransform: CATransform3D {
        reduceMotion ? CATransform3DIdentity : PrismStageTransform.make(yawDegrees: restYaw, pitchDegrees: restPitch)
    }

    /// Hover flattens tilted side cards cleanly to identity (`0°`, `1.0×`) so controls & hit-testing are pixel-exact.
    var hoverTransform: CATransform3D {
        CATransform3DIdentity
    }

    private func currentTargetTransform() -> CATransform3D {
        isHovered ? hoverTransform : restTransform
    }

    func setRestingTilt(yaw: Double, pitch: Double) {
        restYaw = yaw
        restPitch = pitch
        applyTransformImmediately(currentTargetTransform())
    }

    // MARK: Animations

    /// Choreographed entrance: recessed 3D depth → spring overshoot (~320ms settle).
    func animateEntrance(entranceYaw: Double, entrancePitch: Double, delay: CFTimeInterval) {
        guard let layer = tiltView.layer else { return }
        recenterTiltAnchor()
        let rest = currentTargetTransform()
        applyTransformImmediately(rest)
        let begin = CACurrentMediaTime() + delay

        if !reduceMotion {
            let from = PrismStageTransform.make(
                yawDegrees: entranceYaw,
                pitchDegrees: entrancePitch,
                scale: PrismStageMetrics.entranceScale,
                translateZ: -80
            )
            let spring = CASpringAnimation(keyPath: "transform")
            spring.fromValue = NSValue(caTransform3D: from)
            spring.toValue = NSValue(caTransform3D: rest)
            spring.mass = 1
            spring.stiffness = 260
            spring.damping = 24
            spring.initialVelocity = 0
            spring.duration = spring.settlingDuration
            spring.beginTime = begin
            spring.fillMode = .backwards
            layer.add(spring, forKey: "stage.entrance")
        }

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = reduceMotion ? 0.16 : 0.18
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fade.beginTime = begin
        fade.fillMode = .backwards
        layer.add(fade, forKey: "stage.entrance.fade")

        if let blurLayer = blurView.layer {
            let blurFade = CABasicAnimation(keyPath: "opacity")
            blurFade.fromValue = 0
            blurFade.toValue = 1
            blurFade.duration = reduceMotion ? 0.16 : 0.22
            blurFade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            blurFade.beginTime = begin + (reduceMotion ? 0.0 : 0.10)
            blurFade.fillMode = .backwards
            blurLayer.add(blurFade, forKey: "stage.entrance.blur")
        }
    }

    /// Smoothly morphs the resting tilt (mode switch) or flattens on hover.
    func animateRestingTilt(yaw: Double, pitch: Double, duration: CFTimeInterval) {
        restYaw = yaw
        restPitch = pitch
        animate(to: currentTargetTransform(), duration: reduceMotion ? 0 : duration, timing: CAMediaTimingFunction(name: .easeInEaseOut))
    }

    func setHoverFlattened(_ hovering: Bool) {
        if isHovered != hovering { isHovered = hovering }
        animate(to: currentTargetTransform(), duration: reduceMotion ? 0 : 0.16, timing: CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1))
    }

    /// Smooth 3D exit: recede + fade (opacity-only under Reduce Motion).
    func animateExit(delay: CFTimeInterval) {
        guard let layer = tiltView.layer else { return }
        let begin = CACurrentMediaTime() + delay

        if !reduceMotion {
            let current = layer.presentation()?.transform ?? layer.transform
            let target = PrismStageTransform.make(
                yawDegrees: restYaw * 1.8,
                pitchDegrees: restPitch * 1.8 - 3,
                scale: 0.92,
                translateZ: -60
            )
            let move = CABasicAnimation(keyPath: "transform")
            move.fromValue = NSValue(caTransform3D: current)
            move.toValue = NSValue(caTransform3D: target)
            move.duration = 0.2
            move.timingFunction = CAMediaTimingFunction(name: .easeIn)
            move.beginTime = begin
            move.fillMode = .both
            move.isRemovedOnCompletion = false
            layer.add(move, forKey: "stage.exit")
        }

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.18
        fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
        fade.beginTime = begin
        fade.fillMode = .both
        fade.isRemovedOnCompletion = false
        layer.add(fade, forKey: "stage.exit.fade")

        if let blurLayer = blurView.layer {
            let blurFade = CABasicAnimation(keyPath: "opacity")
            blurFade.fromValue = 1
            blurFade.toValue = 0
            blurFade.duration = 0.12
            blurFade.beginTime = begin
            blurFade.fillMode = .both
            blurFade.isRemovedOnCompletion = false
            blurLayer.add(blurFade, forKey: "stage.exit.blur")
        }
    }

    // MARK: Internals

    private func animate(to target: CATransform3D, duration: CFTimeInterval, timing: CAMediaTimingFunction) {
        guard let layer = tiltView.layer else { return }
        let current = layer.presentation()?.transform ?? layer.transform
        layer.removeAnimation(forKey: "stage.tilt")
        applyTransformImmediately(target)
        if duration > 0 {
            let anim = CABasicAnimation(keyPath: "transform")
            anim.fromValue = NSValue(caTransform3D: current)
            anim.toValue = NSValue(caTransform3D: target)
            anim.duration = duration
            anim.timingFunction = timing
            layer.add(anim, forKey: "stage.tilt")
        }

        let newBlurFrame = blurFrame(for: target)
        if duration > 0 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = duration
                ctx.timingFunction = timing
                blurView.animator().frame = newBlurFrame
            }
        } else {
            blurView.frame = newBlurFrame
        }
    }

    private func applyTransformImmediately(_ transform: CATransform3D) {
        guard let layer = tiltView.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = transform
        CATransaction.commit()
    }

    /// AppKit backs views with a bottom-left anchor; re-center it without shifting the visual frame
    /// so 3D rotations pivot around the card's true center.
    private func recenterTiltAnchor() {
        guard let layer = tiltView.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: tiltView.frame.midX, y: tiltView.frame.midY)
        CATransaction.commit()
    }

    private func blurFrame(for transform: CATransform3D) -> NSRect {
        let card = bounds.insetBy(dx: pad, dy: pad)
        guard card.width > 4, card.height > 4 else { return card }
        // The card is centered in the tilt layer, so project its corners around the shared center.
        let insets = PrismStageTransform.coveredInsets(size: card.size, transform: transform)
        let hairline: CGFloat = 1.5
        let rect = NSRect(
            x: card.minX + insets.left + hairline,
            y: card.minY + insets.bottom + hairline,
            width: card.width - insets.left - insets.right - hairline * 2,
            height: card.height - insets.top - insets.bottom - hairline * 2
        )
        return rect.width > 0 && rect.height > 0 ? rect : card
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

// MARK: - Stage Actions (UI → Controller)

@MainActor
protocol PrismStageActions: AnyObject {
    func selectMode(_ mode: PrismStageLayoutMode)
    func ask(prompt: String, displayPrompt: String?, tier: PrismTier, origin: PrismStagePanelRole?)
    func submitInput()
    func toggleSound()
    func toggleConnectors()
    func toggleLock()
    func toggleAutoNarrate()
    func realign()
    func broadcastToTicker()
    func expandToFullCard(showVisual: Bool, turnID: UUID?)
    func healMermaid(turnID: UUID, brokenSource: String, errorMessage: String)
    func closeStage()
    func retryPlan()
    func toggleNarration()
    func speakBrief()
    func speakCard(_ card: PrismStageInsightCard, role: PrismStagePanelRole)
    func speakReply(_ turn: PrismConversationTurn)
    func setAssistantExpanded(_ expanded: Bool)
    func stepAssistant(by delta: Int)
    func retryTurn(_ turn: PrismConversationTurn)
    func copyToClipboard(_ text: String, label: String)
}

// MARK: - Stage Controller

/// Orchestrates Prism Spatial Stage: four floating 3D glass panels + luminous tether overlay +
/// procedural sound + neural narration + a live assistant running on a real, persisted `PrismCardSession`.
@MainActor
public final class PrismStageController: NSObject, NSWindowDelegate {
    /// Hands the live session to the full Prism Card (zero context loss).
    public var onExpandToFullCard: (@MainActor (_ session: PrismCardSession, _ showVisual: Bool, _ turnID: UUID?) -> Void)?
    /// Notifies the coordinator whenever Stage is dismissed so stale async fetches can be invalidated.
    public var onDismissed: (@MainActor () -> Void)?

    public private(set) var isPresented: Bool = false
    public var currentLayoutMode: PrismStageLayoutMode? { model?.layoutMode }
    public var activeSessionID: UUID? { model?.session.sessionID }
    public var activeSession: PrismCardSession? { model?.session }

    let speechEngine: SpeechEngine
    let audioConfig: AudioBriefConfigStore
    private let defaults: UserDefaults
    let sound: PrismStageSoundEngine
    private let overlay = PrismStageConnectorOverlayController()

    private(set) var model: PrismStageModel?
    private var panels: [PrismStagePanelRole: PrismStagePanel] = [:]
    private var containers: [PrismStagePanelRole: PrismStageCardContainerView] = [:]
    private var exitingPanels: [PrismStagePanel] = []
    private var currentLayout: PrismStageLayout?
    private var stageScreen: NSScreen?
    private var hasContextSatellite = false
    private var userMovedRoles: Set<PrismStagePanelRole> = []
    private var isApplyingProgrammaticLayout = false
    private var planTask: Task<Void, Never>?
    private var turnWatchTask: Task<Void, Never>?
    private var keyMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var planCache: [String: PrismStagePlan] = [:]
    private var planCacheOrder: [String] = []
    private var presentationGeneration: UInt64 = 0
    private static let maxPlanCacheEntries = 16

    public init(
        speechEngine: SpeechEngine,
        audioConfig: AudioBriefConfigStore = .shared,
        defaults: UserDefaults = .standard
    ) {
        self.speechEngine = speechEngine
        self.audioConfig = audioConfig
        self.defaults = defaults
        self.sound = PrismStageSoundEngine(isEnabled: PrismStagePreferences.soundEnabled(defaults: defaults))
        super.init()
        let existingIdleHandler = speechEngine.onPlaybackDidIdle
        speechEngine.onPlaybackDidIdle = { [weak self] priorOwner in
            existingIdleHandler?(priorOwner)
            guard let self, let model = self.model else { return }
            if priorOwner == nil || priorOwner == model.speechOwnerID {
                model.narration = nil
                self.overlay.model.narratedRole = nil
            }
        }
    }

    // MARK: Present

    /// Creates a new persisted `PrismCardSession` from ingested input and explodes it into the Stage.
    public func present(ingested: IngestedText, layout: PrismStageLayoutMode? = nil, on screen: NSScreen? = nil) {
        let session = PrismCardSession(ingested: ingested)
        present(session: session, layout: layout, on: screen)
    }

    public func focusExisting() {
        guard isPresented else { return }
        NSApp?.activate(ignoringOtherApps: true)
        for panel in orderedStageWindows {
            panel.orderFront(nil)
        }
        panels[.dock]?.makeKey()
        overlay.orderBelow(orderedStageWindows)
    }

    private func flushExitingPanels() {
        guard !exitingPanels.isEmpty else { return }
        let stale = exitingPanels
        exitingPanels.removeAll()
        for panel in stale {
            panel.delegate = nil
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
            panel.close()
        }
    }

    private func planCacheKey(for session: PrismCardSession) -> String {
        let textHash = session.ingested.text.hashValue
        let sysID = session.systemContext?.id ?? "none"
        let sysBodyHash = session.systemContext?.instructions.hashValue ?? 0
        let imgCount = session.ingested.imagePNGData?.count ?? 0
        return "\(session.sessionID.uuidString)|\(textHash)|\(imgCount)|\(sysID)|\(sysBodyHash)"
    }

    private func storeCachedPlan(_ plan: PrismStagePlan, forKey key: String) {
        planCache[key] = plan
        planCacheOrder.removeAll(where: { $0 == key })
        planCacheOrder.append(key)
        while planCacheOrder.count > Self.maxPlanCacheEntries {
            let evicted = planCacheOrder.removeFirst()
            planCache.removeValue(forKey: evicted)
        }
    }

    /// Adopts an existing live `PrismCardSession` (e.g. handed off from the Prism Card) — zero context loss.
    /// `screen` defaults to the display under the mouse pointer.
    public func present(session: PrismCardSession, layout: PrismStageLayoutMode? = nil, on screen: NSScreen? = nil) {
        guard NSApp != nil else { return }
        flushExitingPanels()
        if isPresented {
            let sameSession = model?.session === session
            tearDown(animated: false, stopSpeech: !sameSession, cancelSessionRun: !sameSession)
        }

        let mode = layout ?? PrismStagePreferences.layoutMode(defaults: defaults)
        let mouse = NSEvent.mouseLocation
        guard let screen = screen ?? NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }

        presentationGeneration &+= 1
        stageScreen = screen
        userMovedRoles = []
        hasContextSatellite = PrismStageContextPolicy.hasContextSatellite(
            hasImage: session.ingested.hasImage,
            captureMethod: session.ingested.method,
            sourceAppName: session.ingested.sourceAppName,
            wordCount: session.ingested.wordCount
        )

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let model = PrismStageModel(
            session: session,
            speechEngine: speechEngine,
            layoutMode: mode,
            soundEnabled: PrismStagePreferences.soundEnabled(defaults: defaults),
            showConnectors: PrismStagePreferences.showConnectors(defaults: defaults),
            autoNarrate: PrismStagePreferences.autoNarrate(defaults: defaults),
            isLocked: PrismStagePreferences.locked(defaults: defaults),
            reduceMotion: reduceMotion
        )
        model.actions = self
        self.model = model
        isPresented = true

        // Rebuild browsable assistant drawer turns from the session's follow-up history (and any in-flight turn).
        let followUpTurns = session.turns.filter { $0.displayPrompt != PrismStagePromptBuilder.displayPrompt }
        if !followUpTurns.isEmpty {
            model.assistantTurnIDs = followUpTurns.map(\.id)
            model.assistantCursor = followUpTurns.count - 1
            if let running = followUpTurns.last(where: \.isRunning) {
                model.isAssistantExpanded = true
                watchTurn(running.id)
            }
        }

        let layoutResult = PrismStageGeometryCalculator.layout(
            mode: mode,
            visibleFrame: screen.visibleFrame,
            hasContextSatellite: hasContextSatellite,
            isAssistantExpanded: model.isAssistantExpanded
        )
        currentLayout = layoutResult
        model.visibleRoles = Set(layoutResult.roles)

        sound.isEnabled = model.soundEnabled
        sound.prewarm()

        NSApp?.activate(ignoringOtherApps: true)
        for placement in layoutResult.placements {
            let panel = makePanel(for: placement, model: model, reduceMotion: reduceMotion)
            panels[placement.role] = panel
            panel.orderFront(nil)
        }
        panels[.dock]?.makeKey()

        overlay.model.reduceMotion = reduceMotion
        overlay.model.highlightedRole = nil
        overlay.model.narratedRole = nil
        overlay.model.morph(to: layoutResult.frames, connectors: layoutResult.connectors, animated: false)
        if model.showConnectors {
            overlay.show(on: screen, below: Array(panels.values), animated: true)
        }

        for placement in layoutResult.placements {
            let delay = Double(placement.role.entranceOrder) * PrismStageMetrics.entranceStagger
            containers[placement.role]?.animateEntrance(
                entranceYaw: placement.entranceYawDegrees,
                entrancePitch: placement.entrancePitchDegrees,
                delay: delay
            )
        }
        sound.play(.stageOpen)

        installKeyMonitor()
        observeScreenChanges()

        let cacheKey = planCacheKey(for: session)
        if let cached = planCache[cacheKey] {
            model.plan = cached
            model.phase = .ready
            if model.autoNarrate { speak(text: cached.narrationScript, target: .brief) }
        } else {
            generatePlan()
        }
    }

    public func dismiss(animated: Bool = true) {
        guard isPresented else { return }
        if animated { sound.play(.stageClose) }
        tearDown(animated: animated, stopSpeech: true, cancelSessionRun: true)
        onDismissed?()
    }

    /// Releases ownership of the active session cleanly without cancelling its in-flight run (for Full Card adoption).
    public func surrenderActiveSession() -> PrismCardSession? {
        guard isPresented, let session = model?.session else { return nil }
        tearDown(animated: false, stopSpeech: true, cancelSessionRun: false)
        return session
    }

    // MARK: Panels

    private func makePanel(for placement: PrismStagePanelPlacement, model: PrismStageModel, reduceMotion: Bool) -> PrismStagePanel {
        let frame = PrismStageMetrics.windowFrame(forCardFrame: placement.frame)
        let panel = PrismStagePanel(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.role = placement.role
        panel.title = "Prism Spatial Stage · \(placement.role.title)"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = false
        panel.level = .floating
        panel.becomesKeyOnlyIfNeeded = false
        panel.isMovableByWindowBackground = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self

        let container = PrismStageCardContainerView(
            frame: NSRect(origin: .zero, size: frame.size),
            rootView: PrismStagePanelRootView(role: placement.role, model: model)
        )
        container.reduceMotion = reduceMotion
        container.autoresizingMask = [.width, .height]
        let role = placement.role
        container.onHoverChanged = { [weak self, weak panel] hovering in
            guard let self, let panel, self.panels[role] === panel else { return }
            self.panelHoverChanged(role: role, hovering: hovering)
        }
        // Keep the interactive Assistant Dock 100% flat at rest so TextField/button hit-testing is razor-sharp.
        let restYaw = role == .dock ? 0 : placement.yawDegrees
        let restPitch = role == .dock ? 0 : placement.pitchDegrees
        container.setRestingTilt(yaw: restYaw, pitch: restPitch)
        panel.contentView = container
        containers[role] = container
        panel.setFrame(frame, display: false)
        return panel
    }

    private var orderedStageWindows: [NSWindow] {
        PrismStagePanelRole.allCases.compactMap { panels[$0] }
    }

    private func activeScreen() -> NSScreen? {
        panels[.dock]?.screen ?? panels.values.first?.screen ?? stageScreen ?? NSScreen.main
    }

    /// Computes the current formation and morphs every panel (frames + resting tilt + tethers).
    private func applyLayout(animated: Bool, spring: Bool = false, respectUserMoves: Bool) {
        guard let model, let screen = activeScreen() else { return }
        let layout = PrismStageGeometryCalculator.layout(
            mode: model.layoutMode,
            visibleFrame: screen.visibleFrame,
            hasContextSatellite: hasContextSatellite,
            isAssistantExpanded: model.isAssistantExpanded
        )
        currentLayout = layout
        stageScreen = screen
        model.visibleRoles = Set(layout.roles)
        let reduceMotion = model.reduceMotion
        let duration = (animated && !reduceMotion) ? PrismStageMetrics.morphDuration : 0
        isApplyingProgrammaticLayout = true

        var targetFrames = layout.frames
        if respectUserMoves {
            for role in userMovedRoles {
                guard let panel = panels[role], let target = layout.frame(for: role) else { continue }
                let current = PrismStageMetrics.cardFrame(forWindowFrame: panel.frame)
                // Keep the user's spot only if the resized frame stays cleanly on screen without overlapping other cards.
                var kept = CGRect(x: current.minX, y: current.minY, width: target.width, height: target.height)
                let bounds = screen.visibleFrame
                if kept.maxY > bounds.maxY { kept.origin.y = bounds.maxY - kept.height }
                if kept.maxX > bounds.maxX { kept.origin.x = bounds.maxX - kept.width }
                kept.origin.x = max(bounds.minX, kept.origin.x)
                kept.origin.y = max(bounds.minY, kept.origin.y)
                let collides = targetFrames.contains { otherRole, otherFrame in
                    otherRole != role && kept.intersects(otherFrame.insetBy(dx: 4, dy: 4))
                }
                if !collides {
                    targetFrames[role] = kept
                }
            }
        } else {
            userMovedRoles.removeAll()
        }

        // Existing panels morph in place.
        if duration > 0 {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = duration
                ctx.allowsImplicitAnimation = true
                ctx.timingFunction = spring
                    ? CAMediaTimingFunction(controlPoints: 0.32, 1.28, 0.52, 1)
                    : CAMediaTimingFunction(name: .easeInEaseOut)
                for placement in layout.placements {
                    guard let panel = panels[placement.role], let card = targetFrames[placement.role] else { continue }
                    let windowFrame = PrismStageMetrics.windowFrame(forCardFrame: card)
                    panel.animator().setFrame(windowFrame, display: true)
                }
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.isApplyingProgrammaticLayout = false
                }
            })
        } else {
            for placement in layout.placements {
                guard let panel = panels[placement.role], let card = targetFrames[placement.role] else { continue }
                let windowFrame = PrismStageMetrics.windowFrame(forCardFrame: card)
                panel.setFrame(windowFrame, display: true)
            }
            isApplyingProgrammaticLayout = false
        }
        for placement in layout.placements {
            let restYaw = placement.role == .dock ? 0 : placement.yawDegrees
            let restPitch = placement.role == .dock ? 0 : placement.pitchDegrees
            containers[placement.role]?.animateRestingTilt(
                yaw: restYaw,
                pitch: restPitch,
                duration: duration
            )
        }

        // Panels that join this formation enter with the choreographed wave.
        for placement in layout.placements where panels[placement.role] == nil {
            let panel = makePanel(for: placement, model: model, reduceMotion: reduceMotion)
            panels[placement.role] = panel
            panel.orderFront(nil)
            containers[placement.role]?.animateEntrance(
                entranceYaw: placement.entranceYawDegrees,
                entrancePitch: placement.entrancePitchDegrees,
                delay: duration > 0 ? 0.08 : 0
            )
        }

        // Panels that leave this formation become non-interactive immediately, recede, and close cleanly.
        let leaving = panels.keys.filter { !layout.roles.contains($0) }
        for role in leaving {
            guard let panel = panels.removeValue(forKey: role) else { continue }
            let container = containers.removeValue(forKey: role)
            panel.delegate = nil
            panel.ignoresMouseEvents = true
            container?.onHoverChanged = nil
            exitingPanels.append(panel)
            container?.animateExit(delay: 0)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(240))
                panel.orderOut(nil)
                panel.close()
                self?.exitingPanels.removeAll(where: { $0 === panel })
            }
        }

        overlay.syncScreen(screen)
        overlay.model.morph(to: targetFrames, connectors: layout.connectors, animated: duration > 0)
        overlay.orderBelow(orderedStageWindows)
    }

    private func panelHoverChanged(role: PrismStagePanelRole, hovering: Bool) {
        guard let model else { return }
        if hovering {
            model.hoveredRole = role
        } else if model.hoveredRole == role {
            model.hoveredRole = nil
        }
        overlay.model.highlightedRole = model.hoveredRole
        containers[role]?.setHoverFlattened(hovering)
    }

    // MARK: Teardown

    private func tearDown(animated: Bool, stopSpeech: Bool, cancelSessionRun: Bool) {
        planTask?.cancel()
        planTask = nil
        turnWatchTask?.cancel()
        turnWatchTask = nil
        removeKeyMonitor()
        removeScreenObserver()

        if cancelSessionRun, let session = model?.session, session.isRunning {
            session.cancel()
        }
        if stopSpeech, let model, model.isStageSpeechActive {
            speechEngine.stop()
        }

        let closing = panels
        let closingContainers = containers
        panels = [:]
        containers = [:]
        currentLayout = nil
        model?.actions = nil
        model = nil
        isPresented = false
        isApplyingProgrammaticLayout = false
        overlay.model.highlightedRole = nil
        overlay.model.narratedRole = nil
        overlay.hide(animated: animated)

        // Immediately detach delegates, hover handlers & mouse input so outgoing panels can never interfere.
        for (role, panel) in closing {
            panel.delegate = nil
            panel.ignoresMouseEvents = true
            closingContainers[role]?.onHoverChanged = nil
        }

        let generation = presentationGeneration
        if animated {
            exitingPanels.append(contentsOf: closing.values)
            let ordered = closing.keys.sorted { $0.entranceOrder > $1.entranceOrder }
            for (index, role) in ordered.enumerated() {
                closingContainers[role]?.animateExit(delay: Double(index) * 0.03)
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(340))
                for panel in closing.values {
                    panel.orderOut(nil)
                    panel.close()
                    self?.exitingPanels.removeAll(where: { $0 === panel })
                }
                guard let self, !self.isPresented, self.presentationGeneration == generation else { return }
                self.sound.shutdown()
            }
        } else {
            for panel in closing.values {
                panel.orderOut(nil)
                panel.close()
            }
            sound.shutdown()
        }
    }

    // MARK: NSWindowDelegate

    public func windowDidMove(_ notification: Notification) {
        guard let panel = notification.object as? PrismStagePanel,
              let role = panel.role,
              panels[role] === panel else { return }
        guard !isApplyingProgrammaticLayout else { return }
        userMovedRoles.insert(role)
        if let movedScreen = panel.screen, role == .dock {
            stageScreen = movedScreen
            overlay.syncScreen(movedScreen)
        }
        overlay.model.setLiveFrame(PrismStageMetrics.cardFrame(forWindowFrame: panel.frame), for: role)
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        overlay.orderBelow(orderedStageWindows)
    }

    // MARK: Keyboard

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKeyDown(event)
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard let window = event.window as? PrismStagePanel,
              panels.values.contains(where: { $0 === window }),
              let model else { return event }

        let responderTextView = window.firstResponder as? NSTextView
        let isEditingText = responderTextView?.isEditable == true
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let chars = event.charactersIgnoringModifiers ?? ""

        // Esc: respect IME marked text first, then blur text field, then close (unless locked).
        if event.keyCode == 53 {
            if let textView = responderTextView, textView.hasMarkedText() {
                return event
            }
            if isEditingText {
                window.makeFirstResponder(nil)
                return nil
            }
            if model.isLocked {
                model.flashLockHint()
                return nil
            }
            closeStage()
            return nil
        }

        if flags == .command, chars.lowercased() == "w" {
            closeStage()
            return nil
        }

        guard !isEditingText, flags.isEmpty else { return event }

        if let digit = Int(chars), let mode = PrismStageLayoutMode(keyNumber: digit) {
            if !event.isARepeat { selectMode(mode) }
            return nil
        }
        if chars == "/" || event.keyCode == 36 {
            if !event.isARepeat { focusAssistantInput() }
            return nil
        }
        if chars == " " {
            // Let focused buttons/controls handle Space naturally.
            if window.firstResponder is NSControl {
                return event
            }
            if !event.isARepeat { toggleNarration() }
            return nil
        }
        return event
    }

    private func focusAssistantInput() {
        guard let model, let dock = panels[.dock] else { return }
        dock.makeKey()
        model.inputFocusRequest &+= 1
    }

    // MARK: Screen changes

    private func observeScreenChanges() {
        removeScreenObserver()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isPresented else { return }
                self.applyLayout(animated: true, respectUserMoves: false)
            }
        }
    }

    private func removeScreenObserver() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
    }

    // MARK: Structured plan

    private func generatePlan() {
        guard let model else { return }
        planTask?.cancel()
        model.phase = .composing
        model.composeStatus = "Composing spatial brief…"
        model.composeCharacters = 0

        let session = model.session
        let sourceText = session.hasOriginalSourceText ? session.ingested.text : session.latestMarkdown
        let imagePNGData = session.ingested.imagePNGData
        guard !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || session.ingested.hasImage else {
            model.phase = .failed("Nothing to brief yet — select text, copy a YouTube link, or capture a screenshot.")
            return
        }
        let instruction = PrismStagePromptBuilder.instruction(hasImage: session.ingested.hasImage)
        let memoryBlock = session.memory.promptBlock()
        let systemInstructions = session.systemContext?.instructions
        let profile = PrismConfigStore.shared.routing.summary

        planTask = Task { @MainActor [weak self, weak model] in
            do {
                let result = try await PrismHarnessRunner.shared.run(
                    tier: .quickSummary,
                    profile: profile,
                    selectedText: sourceText,
                    instruction: instruction,
                    priorTurns: [],
                    imagePNGData: imagePNGData,
                    itemMemoryBlock: memoryBlock,
                    customSystemContext: systemInstructions,
                    calmMode: false,
                    onStatus: { [weak model] status in
                        Task { @MainActor in model?.composeStatus = status }
                    },
                    onPartial: { [weak model] partial in
                        let count = partial.count
                        Task { @MainActor in model?.composeCharacters = count }
                    }
                )
                guard !Task.isCancelled, let self, let model else { return }
                let plan = PrismStageParser.parse(from: result.cleanedMarkdown, fallbackSource: sourceText)
                self.storeCachedPlan(plan, forKey: self.planCacheKey(for: model.session))
                let fallbackPrefix = result.usedFallback ? "Fallback → " : ""
                let metrics = "\(fallbackPrefix)\(result.profile.badgeLabel) · TTFT \(result.ttftMs)ms · \(result.totalMs)ms"
                withAnimation(.easeOut(duration: 0.28)) {
                    model.plan = plan
                    model.phase = .ready
                }
                model.composeMetrics = metrics

                // Persist into Prism history with a stable brief slot (inserted first if follow-ups already ran).
                let turn = PrismConversationTurn(
                    prompt: nil,
                    displayPrompt: PrismStagePromptBuilder.displayPrompt,
                    markdown: plan.formattedMarkdown,
                    status: "",
                    metrics: metrics,
                    isRunning: false,
                    tier: .quickSummary
                )
                if let existingIdx = model.session.turns.firstIndex(where: { $0.displayPrompt == PrismStagePromptBuilder.displayPrompt }) {
                    model.session.turns[existingIdx] = turn
                } else {
                    model.session.turns.insert(turn, at: 0)
                }
                model.session.persistToStore()

                self.sound.play(.assistantReady)
                if model.autoNarrate {
                    self.speak(text: plan.narrationScript, target: .brief)
                }
            } catch {
                guard !Task.isCancelled, let model else { return }
                model.phase = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: Turn watching

    private func watchTurn(_ id: UUID) {
        turnWatchTask?.cancel()
        turnWatchTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(160))
                guard let self, let model = self.model else { return }
                guard let turn = model.session.turns.first(where: { $0.id == id }) else { return }
                if !turn.isRunning {
                    if turn.error == nil {
                        self.sound.play(.assistantReady, pan: self.pan(for: .dock))
                    }
                    return
                }
            }
        }
    }

    // MARK: Speech

    func speak(text: String, target: PrismStageModel.NarrationTarget) {
        guard let model else { return }
        let cleaned = AudioBriefSanitizer.cleanForSpeech(text).trimmingCharacters(in: .whitespacesAndNewlines)
        let spoken = cleaned.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
        guard !spoken.isEmpty else { return }
        let language = audioConfig.languageMode.resolveLanguageCode(for: spoken)
        let ownerID = model.speechOwnerID
        let sessionID = model.session.sessionID
        model.narration = target
        model.narrationText = spoken
        switch target {
        case .brief:
            overlay.model.narratedRole = .signal
        case .card:
            overlay.model.narratedRole = .insights
        case .reply:
            overlay.model.narratedRole = .dock
        }
        let session = model.session
        speechEngine.speak(
            text: spoken,
            language: language,
            config: audioConfig,
            ownerID: ownerID,
            onSaved: { [weak session] savedURL in
                // Route Stage brief MP3 strictly to this Stage's own live session & store record
                // (never an unrelated AudioBrief record, and kept in sync so subsequent saves never revert it).
                if case .brief = target {
                    session?.audioFilePath = savedURL.path
                    PrismSessionStore.shared.attachAudioFile(savedURL, toSessionID: sessionID)
                }
            }
        )
    }

    private func pan(for role: PrismStagePanelRole?) -> Float {
        guard let role, let frame = currentLayout?.frame(for: role), let screen = stageScreen else { return 0 }
        let half = max(1, screen.frame.width / 2)
        return Float(max(-0.6, min(0.6, (frame.midX - screen.frame.midX) / half * 0.6)))
    }
}

// MARK: - Actions

extension PrismStageController: PrismStageActions {
    func selectMode(_ mode: PrismStageLayoutMode) {
        guard let model, mode != model.layoutMode else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
            model.layoutMode = mode
        }
        PrismStagePreferences.setLayoutMode(mode, defaults: defaults)
        sound.play(.modeSwitch)
        applyLayout(animated: true, respectUserMoves: false)
    }

    func ask(prompt: String, displayPrompt: String?, tier: PrismTier, origin: PrismStagePanelRole?) {
        guard let model else { return }
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        sound.play(.cardSelect, pan: pan(for: origin))
        let session = model.session
        if session.isRunning {
            session.cancel()
        }
        session.run(tier: tier, instruction: trimmed, displayPrompt: displayPrompt)
        if let turn = session.turns.last {
            model.assistantTurnIDs.append(turn.id)
            model.assistantCursor = model.assistantTurnIDs.count - 1
            model.assistantView = .answer
            watchTurn(turn.id)
        }
        if !model.isAssistantExpanded {
            setAssistantExpanded(true)
        }
    }

    func submitInput() {
        guard let model else { return }
        let text = model.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.inputText = ""
        ask(prompt: text, displayPrompt: nil, tier: model.inputTier, origin: .dock)
    }

    func toggleSound() {
        guard let model else { return }
        model.soundEnabled.toggle()
        defaults.set(model.soundEnabled, forKey: PrismStagePreferences.soundEnabledKey)
        sound.isEnabled = model.soundEnabled
        if model.soundEnabled {
            sound.prewarm()
            sound.play(.cardSelect)
        }
    }

    func toggleConnectors() {
        guard let model else { return }
        model.showConnectors.toggle()
        defaults.set(model.showConnectors, forKey: PrismStagePreferences.showConnectorsKey)
        sound.play(.cardSelect)
        if model.showConnectors, let screen = activeScreen() {
            overlay.model.morph(to: currentFramesFromWindows(), connectors: currentLayout?.connectors ?? [], animated: false)
            overlay.show(on: screen, below: orderedStageWindows, animated: true)
        } else {
            overlay.hide(animated: true)
        }
    }

    func toggleLock() {
        guard let model else { return }
        model.isLocked.toggle()
        defaults.set(model.isLocked, forKey: PrismStagePreferences.lockedKey)
        sound.play(.cardSelect)
    }

    func toggleAutoNarrate() {
        guard let model else { return }
        model.autoNarrate.toggle()
        defaults.set(model.autoNarrate, forKey: PrismStagePreferences.autoNarrateKey)
        sound.play(.cardSelect)
    }

    func realign() {
        sound.play(.cardSelect)
        applyLayout(animated: true, spring: true, respectUserMoves: false)
    }

    func broadcastToTicker() {
        guard let model, let plan = model.plan else { return }
        guard MiniBoxHandoff.shared.canBroadcastToTicker else {
            ToastHUD.shared.show(
                title: "Ticker Is Not Enabled",
                subtitle: "Enable Ticker in MiniBox Settings to broadcast headlines",
                symbolName: "dot.radiowaves.left.and.right",
                accent: MiniBoxTheme.signalAmber
            )
            return
        }
        let entity = MiniBoxEntity.text(
            plan.coreTakeaway,
            title: plan.headline,
            details: plan.tickerDetails,
            sourceAppID: "prism",
            sourceName: "Prism Stage · \(model.session.ingested.sourceAppName)"
        )
        if MiniBoxHandoff.shared.broadcastToTicker(entity) {
            sound.play(.cardSelect)
            ToastHUD.shared.show(
                title: "Broadcasted to Ticker",
                subtitle: String(plan.headline.prefix(56)),
                symbolName: "dot.radiowaves.left.and.right",
                accent: PrismStageModel.accent
            )
        }
    }

    func expandToFullCard(showVisual: Bool, turnID: UUID?) {
        guard let model else { return }
        let session = model.session
        if showVisual {
            if let turnID,
               let matchingArtifact = session.turns.first(where: { $0.id == turnID })?.visualArtifact {
                session.activeVisualArtifact = matchingArtifact
                session.activeVisualTurnID = turnID
                session.showVisualTab = true
            } else if session.activeVisualArtifact != nil {
                session.showVisualTab = true
            }
        }
        guard let handler = onExpandToFullCard else { return }
        sound.play(.modeSwitch)
        // Stop Stage-owned narration cleanly on handoff (Full Card does not own Stage narration controls)
        // while preserving any live assistant turn on `session`.
        tearDown(animated: true, stopSpeech: true, cancelSessionRun: false)
        handler(session, showVisual, turnID)
    }

    func healMermaid(turnID: UUID, brokenSource: String, errorMessage: String) {
        model?.session.healMermaidIfNeeded(turnID: turnID, brokenSource: brokenSource, errorMessage: errorMessage)
    }

    func closeStage() {
        dismiss(animated: true)
    }

    func retryPlan() {
        guard let model else { return }
        planCache.removeValue(forKey: planCacheKey(for: model.session))
        sound.play(.cardSelect)
        generatePlan()
    }

    func speakBrief() {
        guard let model else { return }
        if model.narration == .brief, model.isStageSpeechActive {
            speechEngine.togglePlayPause()
            return
        }
        guard let plan = model.plan else { return }
        sound.play(.cardSelect, pan: pan(for: .signal))
        speak(text: plan.narrationScript, target: .brief)
    }

    func toggleNarration() {
        guard let model else { return }
        if model.isStageSpeechActive {
            speechEngine.togglePlayPause()
            return
        }
        // Drawer open with a finished reply → read the reply; otherwise the spoken brief.
        if model.isAssistantExpanded, let turn = model.activeAssistantTurn, !turn.isRunning, !turn.markdown.isEmpty {
            speakReply(turn)
            return
        }
        guard let plan = model.plan else { return }
        speak(text: plan.narrationScript, target: .brief)
    }

    func speakCard(_ card: PrismStageInsightCard, role: PrismStagePanelRole) {
        guard let model else { return }
        if model.narration == .card(card.id), model.isStageSpeechActive {
            speechEngine.togglePlayPause()
            return
        }
        sound.play(.cardSelect, pan: pan(for: role))
        speak(text: card.spokenText, target: .card(card.id))
    }

    func speakReply(_ turn: PrismConversationTurn) {
        guard let model else { return }
        if model.narration == .reply(turn.id), model.isStageSpeechActive {
            speechEngine.togglePlayPause()
            return
        }
        let text = turn.deSlopReport?.formattedMarkdown ?? turn.markdown
        speak(text: text, target: .reply(turn.id))
    }

    func setAssistantExpanded(_ expanded: Bool) {
        guard let model, model.isAssistantExpanded != expanded else { return }
        model.isAssistantExpanded = expanded
        applyLayout(animated: true, respectUserMoves: true)
    }

    func stepAssistant(by delta: Int) {
        guard let model, !model.assistantTurnIDs.isEmpty else { return }
        let next = max(0, min(model.assistantTurnIDs.count - 1, model.assistantCursor + delta))
        guard next != model.assistantCursor else { return }
        model.assistantCursor = next
        sound.play(.cardSelect, pan: pan(for: .dock))
    }

    func retryTurn(_ turn: PrismConversationTurn) {
        guard let model else { return }
        model.assistantTurnIDs.removeAll(where: { $0 == turn.id })
        ask(prompt: turn.prompt ?? "", displayPrompt: turn.displayPrompt, tier: turn.tier, origin: .dock)
    }

    func copyToClipboard(_ text: String, label: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(trimmed, forType: .string)
        sound.play(.cardSelect)
        model?.showCopied(label)
    }

    private func currentFramesFromWindows() -> [PrismStagePanelRole: CGRect] {
        var frames: [PrismStagePanelRole: CGRect] = [:]
        for (role, panel) in panels {
            frames[role] = PrismStageMetrics.cardFrame(forWindowFrame: panel.frame)
        }
        return frames
    }
}
