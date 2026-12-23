import AppKit
@testable import PermissionFlow
import SwiftUI
import Testing
@testable import SamPermissions

struct FlowTests {
    @Test func grantedHasNoReason() {
        #expect(Flow.reason(.granted, identityChanged: true) == nil)
    }

    @Test func neverAskedIsNotAllowed() {
        #expect(Flow.reason(.notAsked, identityChanged: false) == .notAllowed)
    }

    @Test func switchedOffOrResetIsNotAllowed() {
        #expect(Flow.reason(.denied, identityChanged: false) == .notAllowed)
    }

    @Test func oldSignatureIsStaleGrant() {
        #expect(Flow.reason(.denied, identityChanged: true) == .staleGrant)
    }

    @Test func switchOnBeforeStartNeedsRelaunch() {
        #expect(Flow.reason(.needsRelaunch, identityChanged: false) == .needsRelaunch)
    }

    @Test func preflightWins() {
        #expect(Flow.access(Reading(preflight: true, titledWindows: 0), asked: true, reopenedForGrant: true) == .granted)
    }

    @Test func titlesWithoutPreflightMeanReopen() {
        #expect(Flow.access(Reading(preflight: false, titledWindows: 3), asked: true, reopenedForGrant: false) == .needsRelaunch)
    }

    @Test func noReopenLoopAfterOwnReopen() {
        #expect(Flow.access(Reading(preflight: false, titledWindows: 3), asked: true, reopenedForGrant: true) == .denied)
    }

    @Test func neverAskedPrompts() {
        let access = Flow.access(Reading(preflight: false, titledWindows: 0), asked: false, reopenedForGrant: false)
        #expect(access == .notAsked)
        #expect(Flow.step(access, pane: .screenRecording, identityChanged: false, tries: 0, settingsChanged: false) == .prompt)
    }

    @Test func grantedDoesNothing() {
        #expect(Flow.step(.granted, pane: .screenRecording, identityChanged: true, tries: 2, settingsChanged: true) == .nothing)
    }

    @Test func staleProcessReopensNeverResets() {
        #expect(Flow.step(.needsRelaunch, pane: .screenRecording, identityChanged: true, tries: 1, settingsChanged: true) == .reopen)
        #expect(Flow.step(.denied, pane: .screenRecording, identityChanged: true, tries: 1, settingsChanged: true) == .reopen)
    }

    @Test func requestAsksOnlyOnce() {
        var prompts = 0, asks = 0, marked = 0
        func run(_ access: Access, confirm: Bool = true, allow: Bool = false) -> Answer {
            Flow.request(access, confirm: { prompts += 1; return confirm }, ask: { asks += 1; return allow },
                         markAsked: { marked += 1 })
        }
        #expect(run(.notAsked) == .denied)
        #expect((prompts, asks, marked) == (1, 1, 1))
        // Denied, then the hotkey again: no app prompt and no macOS prompt, only the Fix banner.
        #expect(run(.denied) == .denied)
        #expect(run(.needsRelaunch) == .denied)
        #expect((prompts, asks) == (1, 1))
        #expect(run(.notAsked, confirm: false) == .cancelled)
        #expect((prompts, asks, marked) == (2, 1, 2))
        #expect(run(.granted) == .granted)
        #expect(run(.notAsked, allow: true) == .granted)
    }

    @Test func denyAtPromptThenFixOpensPane() {
        #expect(Flow.step(.denied, pane: .screenRecording, identityChanged: false, tries: 0, settingsChanged: true) == .openPane)
    }

    @Test func oldSignatureResets() {
        #expect(Flow.step(.denied, pane: .screenRecording, identityChanged: true, tries: 0, settingsChanged: false) == .reset)
        #expect(Flow.step(.denied, pane: .accessibility, identityChanged: false, tries: 1, settingsChanged: false) == .reset)
    }

    @Test func firstDeniedClickOnlyGuides() {
        #expect(Flow.step(.denied, pane: .accessibility, identityChanged: false, tries: 0, settingsChanged: false) == .openPane)
    }

    @Test func loopStopsResetting() {
        #expect(Flow.step(.denied, pane: .screenRecording, identityChanged: true, tries: 2, settingsChanged: false) == .openPane)
    }

    @Test func paneWithoutRequestOpensPane() {
        for pane in PermissionFlowPane.allCases where !Flow.askable.contains(pane) {
            #expect(Flow.step(.notAsked, pane: pane, identityChanged: false, tries: 0, settingsChanged: false) == .openPane)
        }
        #expect(Flow.step(.notAsked, pane: .microphone, identityChanged: false, tries: 0, settingsChanged: false) == .prompt)
    }

    @Test func liveGrantPaneNeverResetsOrReopens() {
        for pane in PermissionFlowPane.allCases where !Flow.repairable.contains(pane) {
            #expect(Flow.step(.denied, pane: pane, identityChanged: true, tries: 1, settingsChanged: true) == .openPane)
        }
    }

    @Test @MainActor func panelNeverAsksForAccessibility() {
        #expect(SamPermissions.flowConfiguration.promptForAccessibilityTrust == false)
    }

    @Test func settingsPagesOpenTheRightPaneWithOneLine() {
        #expect(SettingsPage.loginItems.url.absoluteString == "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
        #expect(SettingsPage.automation(target: "com.apple.finder").url.absoluteString.hasSuffix("?Privacy_Automation"))
        #expect(SettingsPage.cameraExtensions.url.absoluteString.hasSuffix("extensionPointIdentifier=com.apple.system_extension.cmio.extension-point"))
        #expect(SettingsPage.cameraExtensions.name == "Camera Extensions")
        #expect(SettingsPage.permission(.camera).url == PermissionFlowPane.camera.settingsURL)
        #expect(SettingsPage.loginItems.line(app: "Task Manager") == "Turn on the switch next to Task Manager.")
    }

    @Test func launchArgument() {
        #expect(SamPermissions.pane(after: "--sam-permission-ask", in: ["app", "--sam-permission-ask", "screenRecording"]) == .screenRecording)
        #expect(SamPermissions.pane(after: "--sam-permission-ask", in: ["app", "--sam-permission-ask"]) == nil)
    }

    @MainActor @Test func appStatusReplacesBuiltInRead() async {
        #expect(await SamPermissions.status(.loginItems, allowed: { false }) { _ in true } == false)
        #expect(await SamPermissions.status(.loginItems, allowed: { true }) { _ in false } == true)
        #expect(await SamPermissions.status(.permission(.camera), allowed: nil) { _ in true } == true)
        #expect(await SamPermissions.status(.localNetwork, allowed: nil) { _ in true } == nil)
        // PermissionFlow's file probe can read granted while the app is still blocked.
        #expect(await SamPermissions.status(.permission(.fullDiskAccess), allowed: { false }) { _ in true } == false)
    }

    @Test func everyPaneHasItsSettingsName() {
        let names: [PermissionFlowPane: String] = [
            .accessibility: SettingsPage.accessibilityName(ProcessInfo.processInfo.operatingSystemVersion),
            .appManagement: "App Management", .bluetooth: "Bluetooth", .calendars: "Calendars", .camera: "Camera",
            .developerTools: "Developer Tools", .fullDiskAccess: "Full Disk Access",
            .inputMonitoring: "Input Monitoring", .mediaAppleMusic: "Media & Apple Music",
            .microphone: "Microphone", .reminders: "Reminders", .screenRecording: "Screen Recording",
        ]
        for pane in PermissionFlowPane.allCases {
            #expect(SettingsPage.permission(pane).name == names[pane])
        }
    }

    @Test func accessibilityPageNameFollowsTheSystem() {
        func name(_ major: Int, _ minor: Int) -> String {
            SettingsPage.accessibilityName(.init(majorVersion: major, minorVersion: minor, patchVersion: 0))
        }
        #expect(name(26, 5) == "Accessibility")
        #expect(name(27, 2) == "Device Control and Data Access")
        #expect(name(27, 3) == "System & App Protection Override")
        #expect(name(28, 0) == "System & App Protection Override")
    }

    /// Both panels must call the page the same, on every macOS.
    @Test func permissionFlowNamesTheAccessibilityPageTheSameWay() {
        for (major, minor) in [(26, 5), (27, 0), (27, 2), (27, 3), (28, 0)] {
            let version = OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)
            let key = PermissionFlowResources.accessibilityName(operatingSystemVersion: version)
            #expect(PermissionFlowResources.localizedString(for: key, localeIdentifier: "en")
                == SettingsPage.accessibilityName(version))
        }
    }

    /// From 27.3 the lists take no dragged app, so PermissionFlow must show its + instructions, not the drag card.
    @Test func permissionFlowDropsTheDragCardOnMacOS27_3() throws {
        for pane in [PermissionFlowPane.accessibility, .inputMonitoring, .screenRecording] {
            func guide(_ minor: Int) -> PermissionFlowPane.PickerGuide? {
                pane.pickerGuide(operatingSystemVersion: .init(majorVersion: 27, minorVersion: minor, patchVersion: 0))
            }
            #expect(guide(2) == nil)
            let text = try #require(guide(3)).instructions(appName: "Hushpen", localeIdentifier: "en")
            #expect(text.range(of: "Hushpen") != nil)
            #expect(text.range(of: "+") != nil)
        }
    }

    /// The + picker shows file names, whatever the bundle calls itself.
    @Test func guideUsesTheNameShownInApplications() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let outer = root.appendingPathComponent("Main App.app")
        let helper = outer.appendingPathComponent("Contents/Helpers/Agents Helper.app")
        for app in [outer, helper] {
            let contents = app.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info = ["CFBundleName": "Other", "CFBundleDisplayName": "Other", "CFBundlePackageType": "APPL"]
            try PropertyListEncoder().encode(info).write(to: contents.appendingPathComponent("Info.plist"))
        }
        #expect(SettingsPage.appName(at: outer) == "Main App")
        #expect(SettingsPage.outerAppName(of: outer) == nil)
        #expect(SettingsPage.appName(at: helper) == "Agents Helper")
        #expect(SettingsPage.outerAppName(of: helper) == "Main App")
    }

    @Test func localNetworkLineFollowsTheSystem() {
        #expect(SettingsPage.localNetwork.line(app: "Hushpen", macOS27_3: true)
            == "Click Local Network, then turn on the switch next to Hushpen.")
        #expect(SettingsPage.localNetwork.line(app: "Hushpen", macOS27_3: false)
            == "Turn on the switch next to Hushpen.")
    }

    @Test func fullDiskAccessLineFollowsTheSystem() {
        let page = SettingsPage.permission(.fullDiskAccess)
        #expect(page.line(app: "Hushpen", macOS27_3: true)
            == "Click Full Disk Access, then + to add Hushpen. Choose Bypass System Protections.")
        #expect(page.line(app: "Agents Helper", inside: "Main App", macOS27_3: true)
            == "Click Full Disk Access, then +. Press ⇧⌘G and paste the path to add Agents Helper, inside Main App. "
            + "Choose Bypass System Protections.")
        #expect(page.line(app: "Hushpen", macOS27_3: false) == "Click + or turn on the switch next to Hushpen.")
        #expect(SettingsPage.permission(.camera).line(app: "Hushpen", macOS27_3: true)
            == "Turn on the switch next to Hushpen.")
    }

    @Test func fullDiskAccessGetsItsOwnPanelOnMacOS27_3() {
        func uses(_ pane: PermissionFlowPane, _ major: Int, _ minor: Int, _ patch: Int) -> Bool {
            SamPermissions.usesPermissionFlowPanel(for: pane, osVersion: .init(majorVersion: major, minorVersion: minor, patchVersion: patch))
        }
        #expect(uses(.fullDiskAccess, 26, 5, 0))
        #expect(uses(.fullDiskAccess, 27, 2, 1))
        #expect(!uses(.fullDiskAccess, 27, 3, 0))
        #expect(!uses(.fullDiskAccess, 28, 0, 0))
        #expect(uses(.screenRecording, 27, 3, 0))
        #expect(!uses(.camera, 27, 2, 1))
    }

    @Test @MainActor func panelHostsSwiftUIInAPlainContainer() throws {
        // A name long enough to wrap the text to several lines on every macOS.
        let panel = SettingsGuide.makePanel(GuidePanelView(page: .permission(.camera),
                                                           app: "An App With A Name That Is Far Too Long To Fit On One Line",
                                                           icon: NSImage(), close: {}))
        let container = try #require(panel.contentView)
        #expect(type(of: container) == NSView.self)
        let host = try #require(container.subviews.first as? NSHostingView<GuidePanelView>)
        // 96 is the floor for one line and would clip this text; 4096 is the measuring height.
        #expect((110..<300).contains(SettingsGuide.height(of: panel, width: 420)))
        #expect(host.frame == container.bounds)
    }
}
