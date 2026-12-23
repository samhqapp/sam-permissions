import AppKit
import CoreLocation
import CoreServices
import PermissionFlow
import ServiceManagement
import SwiftUI
import UserNotifications

/// A System Settings page an app sends the user to. PermissionFlow's drag panel covers most privacy panes;
/// these pages get SamPermissions' own panel, which looks the same and shows one plain line instead of the drag card.
public enum SettingsPage: Equatable, Sendable {
    /// Login Items & Extensions, such as an `SMAppService` helper waiting for approval.
    case loginItems
    /// The Camera Extensions list, where a virtual camera waits for approval. Pass `allowed`: macOS gives no status here.
    case cameraExtensions
    /// Apple Events to another app, by bundle id, such as `com.apple.finder`.
    case automation(target: String)
    case locationServices
    case localNetwork
    /// This app's own Notifications page.
    case notifications
    /// A privacy pane. Panes with PermissionFlow's drag panel show that panel; the rest, and Full Disk Access on
    /// macOS 27.3 and later, show this one.
    case permission(PermissionFlowPane)

    var url: URL {
        let privacy = "x-apple.systempreferences:com.apple.preference.security?"
        return switch self {
        case .loginItems: URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!
        case .cameraExtensions:
            URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier="
                + "com.apple.system_extension.cmio.extension-point")!
        case .automation: URL(string: privacy + "Privacy_Automation")!
        case .locationServices: URL(string: privacy + "Privacy_LocationServices")!
        case .localNetwork: URL(string: privacy + "Privacy_LocalNetwork")!
        case .notifications:
            URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id="
                + (Bundle.main.bundleIdentifier ?? ""))!
        case .permission(let pane): pane.settingsURL
        }
    }

    /// Login Items goes through Apple's own call, which survives a changed Settings URL.
    func open() {
        if self == .loginItems { SMAppService.openSystemSettingsLoginItems() } else { NSWorkspace.shared.open(url) }
    }

    var name: String {
        switch self {
        case .loginItems: "Login Items"
        case .cameraExtensions: "Camera Extensions"
        case .automation: "Automation"
        case .locationServices: "Location Services"
        case .localNetwork: "Local Network"
        case .notifications: "Notifications"
        case .permission(let pane):
            switch pane {
            case .accessibility: Self.accessibilityName()
            case .appManagement: "App Management"
            case .bluetooth: "Bluetooth"
            case .calendars: "Calendars"
            case .camera: "Camera"
            case .developerTools: "Developer Tools"
            case .fullDiskAccess: "Full Disk Access"
            case .inputMonitoring: "Input Monitoring"
            case .mediaAppleMusic: "Media & Apple Music"
            case .microphone: "Microphone"
            case .reminders: "Reminders"
            case .screenRecording: "Screen Recording"
            }
        }
    }

    /// macOS 27 and 27.3 each renamed the page; its link stayed the same.
    static func accessibilityName(
        _ version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> String {
        if isMacOS27_3OrLater(version) { return "System & App Protection Override" }
        return version.majorVersion >= 27 ? "Device Control and Data Access" : "Accessibility"
    }

    /// From 27.3 the Full Disk Access link (macOS stops it on purpose) and the Local Network link (not a known
    /// anchor) open only the Privacy & Security list, so their lines start with the row to click.
    /// `outer` is the app in Applications that holds this helper app; see `outerAppName(of:)`.
    func line(app: String, inside outer: String? = nil, macOS27_3: Bool = isMacOS27_3OrLater()) -> String {
        switch self {
        case .automation(let target): "Turn on \(Self.appName(bundleID: target)) under \(app)."
        case .notifications: "Turn on Allow notifications."
        case .localNetwork where macOS27_3: "Click Local Network, then turn on the switch next to \(app)."
        case .permission(.fullDiskAccess) where macOS27_3:
            if let outer {
                "Click Full Disk Access, then +. Press ⇧⌘G and paste the path to add \(app), inside \(outer). Choose Bypass System Protections."
            } else {
                "Click Full Disk Access, then + to add \(app). Choose Bypass System Protections."
            }
        case .permission(.fullDiskAccess): "Click + or turn on the switch next to \(app)."
        default: "Turn on the switch next to \(app)."
        }
    }

    /// macOS 27.3 removed drag and drop into Full Disk Access and no longer lists apps there by itself.
    static func isMacOS27_3OrLater(
        _ version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> Bool {
        version.majorVersion > 27 || (version.majorVersion == 27 && version.minorVersion >= 3)
    }

    /// True once the user allowed it. nil: macOS gives no status, so the panel closes only with Settings.
    /// `.permission` is read by SamPermissions.
    func granted() async -> Bool? {
        switch self {
        // shortcut: reads the main app only; an app that waits on a helper's approval reads that service itself.
        case .loginItems: return SMAppService.mainApp.status == .enabled
        case .automation(let target): return await Task.detached { Self.canAutomate(target) }.value
        case .locationServices: return CLLocationManager().authorizationStatus == .authorizedAlways
        case .notifications:
            return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
        case .cameraExtensions, .localNetwork, .permission: return nil
        }
    }

    /// Never asks: `askUserIfNeeded` is false.
    private static func canAutomate(_ bundleID: String) -> Bool {
        var target = AEAddressDesc()
        defer { AEDisposeDesc(&target) }
        let made = bundleID.withCString { AECreateDesc(DescType(typeApplicationBundleID), $0, strlen($0), &target) }
        guard made == noErr else { return false }
        return AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard),
                                                     false) == noErr
    }

    static func appName(bundleID: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map(appName(at:)) ?? bundleID
    }

    static func appName(at url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// The app in Applications that holds a helper app, such as `Outer.app/Contents/Helpers/Helper.app`; nil when
    /// `url` is not inside another app. macOS grants the helper itself, but the + picker shows only the outer app.
    static func outerAppName(of url: URL) -> String? {
        let parts = url.pathComponents
        guard let index = parts.dropLast().firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        return appName(at: URL(fileURLWithPath: NSString.path(withComponents: Array(parts[...index]))))
    }
}

/// The panel under System Settings. It follows the window from window-server bounds (no Accessibility), never
/// takes focus, and closes when Settings closes or the status reads granted.
@MainActor
final class SettingsGuide {
    // Copied from PermissionFlow's FloatingDropPanel so both panels sit in the same place.
    private static let sidebarWidth: CGFloat = 230
    private static let screenInset: CGFloat = 12
    private var panel: NSPanel?
    private var watch: Task<Void, Never>?

    func show(_ page: SettingsPage, from source: CGRect?, granted: @escaping @MainActor () async -> Bool?) {
        close()
        let app = SettingsPage.appName(at: Bundle.main.bundleURL)
        let outer = SettingsPage.outerAppName(of: Bundle.main.bundleURL)
        let panel = Self.makePanel(GuidePanelView(page: page, app: app, outer: outer, path: Bundle.main.bundlePath,
                                                  icon: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath),
                                                  close: { [weak self] in self?.close() }))
        self.panel = panel
        watch = Task { [weak self] in
            var last: CGRect?, misses = 0, movedAt = Date.distantPast, checkedAt = Date.distantPast
            let start = Date()
            while Date().timeIntervalSince(start) < 600 {
                guard let self, !Task.isCancelled else { return }
                if let frame = Self.settingsFrame() {
                    misses = 0
                    if frame != last { self.place(panel, under: frame, flyFrom: last == nil ? source : nil); movedAt = Date() }
                    last = frame
                } else {
                    misses += 1
                    if misses >= (last == nil ? 100 : 2) { break }
                }
                if Date().timeIntervalSince(checkedAt) >= 1 {
                    checkedAt = Date()
                    if await granted() == true { break }
                }
                let moving = last == nil || Date().timeIntervalSince(movedAt) < 1
                try? await Task.sleep(for: .milliseconds(moving ? 100 : 1000))
            }
            if !Task.isCancelled { self?.close() }
        }
    }

    func close() {
        watch?.cancel()
        watch = nil
        panel?.close()
        panel = nil
    }

    static func makePanel(_ view: GuidePanelView) -> NSPanel {
        let panel = GuidePanel(contentRect: CGRect(x: 0, y: 0, width: 420, height: 96),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .utilityWindow
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        host.safeAreaRegions = []
        // A plain container: a hosting view as contentView can crash AppKit's constraint pass while the frame animates.
        let container = NSView(frame: CGRect(origin: .zero, size: panel.frame.size))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        panel.contentView = container
        return panel
    }

    static func height(of panel: NSPanel, width: CGFloat) -> CGFloat {
        guard let host = panel.contentView?.subviews.first as? NSHostingView<GuidePanelView> else { return 96 }
        // Not fittingSize: it is always zero for the panel's host, whose sizing options are off.
        let fit = NSHostingController(rootView: host.rootView).sizeThatFits(in: NSSize(width: width, height: 4096))
        return max(96, fit.height)
    }

    private func place(_ panel: NSPanel, under settings: CGRect, flyFrom source: CGRect?) {
        let screen = NSScreen.screens.first { $0.frame.intersects(settings) }?.visibleFrame ?? settings
        let width = min(max(240, settings.width - Self.sidebarWidth), screen.width - Self.screenInset * 2)
        let height = Self.height(of: panel, width: width)
        let x = max(screen.minX + Self.screenInset, min(settings.minX + Self.sidebarWidth,
                                                        screen.maxX - width - Self.screenInset))
        let y = max(screen.minY + Self.screenInset, min(settings.minY - height, screen.maxY - height - Self.screenInset))
        let target = CGRect(x: x, y: y, width: width, height: height)
        let firstShow = !panel.isVisible
        if let source, firstShow, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(target.offsetBy(dx: source.midX - target.midX, dy: source.midY - target.midY), display: true)
            panel.alphaValue = 0.9
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.45
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: true)
                panel.animator().alphaValue = 1
            }
        } else {
            panel.setFrame(target, display: true)
            panel.orderFrontRegardless()
        }
    }

    /// System Settings' largest on-screen window, in AppKit coordinates. Same read as PermissionFlow's
    /// tracker without its Accessibility path.
    static func settingsFrame() -> CGRect? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
                .first(where: { $0.activationPolicy != .prohibited })?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]],
              let top = NSScreen.screens.first?.frame.maxY else { return nil }
        return windows
            .filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int ?? 0) == 0
                && ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0 }
            .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
            .filter { $0.width > 320 && $0.height > 240 }
            .max { $0.width * $0.height < $1.width * $1.height }
            // Window-server rects start at the top left of the main screen; the 3 pt matches PermissionFlow.
            .map { CGRect(x: $0.minX, y: top - $0.maxY - 3, width: $0.width, height: $0.height) }
    }
}

private final class GuidePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// PermissionFlow's panel look (material, radii, header, app card), with one plain line in place of the drag card.
struct GuidePanelView: View {
    let page: SettingsPage
    let app: String
    var outer: String?
    var path = ""
    let icon: NSImage
    let close: () -> Void
    @State private var copied = false

    /// Only the + picker needs the path: it cannot open the outer app to reach the helper.
    private var needsPath: Bool {
        outer != nil && page == .permission(.fullDiskAccess) && SettingsPage.isMacOS27_3OrLater()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 3) {
                GuideArrow()
                Text(title)
                    .font(.system(size: 14))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.primary, .secondary.opacity(0.35))
                }
                .buttonStyle(.borderless)
            }
            HStack(spacing: 8) {
                Image(nsImage: icon).resizable().frame(width: 32, height: 32).cornerRadius(10)
                Text(page.line(app: app, inside: outer))
                    .font(.system(size: 16))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if needsPath {
                    Button {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(path, forType: .string)
                    } label: {
                        // A fixed width, so the text beside it does not move.
                        Text(copied ? "Copied" : "Copy Path").frame(width: 66)
                    }
                }
            }
            .padding(6)
            .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.primary.opacity(0.085), lineWidth: 1))
        }
        .padding(.top, 8)
        .padding(.bottom, 12)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.primary.opacity(0.14), lineWidth: 1))
        )
    }

    private var title: AttributedString {
        (try? AttributedString(markdown: "Allow **\(app)** in **\(page.name)**.")) ?? AttributedString(app)
    }
}

/// PermissionFlow's header arrow: it points up at the list and wiggles, still under Reduce Motion.
private struct GuideArrow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wiggle = false

    var body: some View {
        Image(systemName: "arrowshape.up.fill")
            .font(.system(size: 14, weight: .bold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(.tint)
            .rotationEffect(.degrees(reduceMotion ? 0 : (wiggle ? 12 : -12)))
            .offset(y: reduceMotion ? 0 : (wiggle ? -2 : 1))
            .animation(.easeInOut(duration: 0.22).repeatForever(autoreverses: true), value: wiggle)
            .onAppear { wiggle = true }
    }
}
