<h1 align="center">SamPermissions</h1>

<p align="center">
  <b>One Fix button for macOS privacy permissions.</b>
</p>

<p align="center">
  <a href="#installation">Installation</a> &nbsp;·&nbsp;
  <a href="#usage">Usage</a> &nbsp;·&nbsp;
  <a href="#permissions">Permissions</a>
</p>

## Why SamPermissions

<img src="docs/art/fix-flow.png" width="800" alt="The app explains why it needs Accessibility. If the user denies the macOS request, Fix opens Settings and a panel for dragging the app into the list.">

- **Every privacy permission.** One flow for all of them: your short prompt once, the macOS request, then Fix opens the right pane with a panel beside System Settings that shows what to do.
- **Repair an old grant.** If a signing change breaks Screen Recording access, Fix clears the old grant and helps the user allow access again.
- **Reopen once when needed.** If the running app can't see a new Screen Recording grant, SamPermissions reopens the app to pick it up.
- **Offer a report.** After three tries without access in ten minutes, your app gets a short report it can offer to the user.

## Installation

Requires macOS 14 or later and Swift 6.1 or later.

Add the package to your Swift Package Manager dependencies.

```swift
.package(url: "https://github.com/samhqapp/sam-permissions.git", exact: "0.3.6")
```

Add the product to your app target's dependencies.

```swift
.product(name: "SamPermissions", package: "sam-permissions")
```

## Usage

Call `handleLaunch()` once at app launch. Call `resolve(_:from:)` when the user presses Fix. Pass the Fix button's frame in screen coordinates as `from`, and the panel flies out of the button.

```swift
import SamPermissions
import SwiftUI

@main
struct MyApp: App {
    init() {
        SamPermissions.shared.handleLaunch()
    }

    var body: some Scene {
        WindowGroup {
            Button("Fix Screen Recording") {
                SamPermissions.shared.resolve(.screenRecording)
            }
        }
    }
}
```

Set `SamPermissions.shared.onLoop` if you want your app to offer the report to the user.

Call `request(_:confirm:)` when a feature first needs access, such as a capture hotkey. Only the first call runs `confirm` (your own explanation) and the macOS request. SamPermissions remembers a Cancel or Deny, so later calls return `.denied` with no prompt, and your app shows Fix. Microphone, camera, calendars, and reminders answer later, so use `await requestAccess(_:confirm:)` for them to get the user's answer. Never call a macOS permission request yourself.

Call `reason(_:)` to pick the line you show beside Fix. It returns `nil` when access is granted, `.notAllowed` when the permission was never asked, switched off, or reset, `.staleGrant` when the switch is on for an old signature of the app, and `.needsRelaunch` when the switch is on but the app must restart to see it.

<img src="docs/art/repair.png" width="800" alt="After a signing change, Fix clears the stale Screen Recording grant and reopens the app to ask again. If macOS still reports the old status after approval, the app reopens once to see the grant.">

## Permissions

The panel next to System Settings needs no extra permission.

| Permission | First ask | Fix opens | New grant picked up |
| --- | --- | --- | --- |
| Accessibility | macOS prompt | Pane and panel | Live |
| Screen Recording | macOS prompt | Pane and panel | After one reopen if macOS keeps the old status |
| Input Monitoring | macOS prompt | Pane and panel | Live |
| Microphone | macOS prompt | Pane and guide panel | Live |
| Camera | macOS prompt | Pane and guide panel | Live |
| Calendars | macOS prompt | Pane and guide panel | Live |
| Reminders | macOS prompt | Pane and guide panel | Live |
| Bluetooth | None | Pane and panel | Live |
| Full Disk Access | None | Pane and panel (guide panel on macOS 27.3 or later) | Live |
| App Management | None | Pane and panel | No status from macOS |
| Developer Tools | None | Pane and panel | No status from macOS |
| Media & Apple Music | None | Pane and panel | Live |

Microphone, camera, calendars, and reminders show only apps that asked, so they get SamPermissions' own panel instead of PermissionFlow's: the same look, with one line such as "Turn on the switch next to Task Manager." For a pane with no status, `access(_:)` never reads granted; check by using the feature. Fix repairs an old-signature grant with a reset only for Accessibility and Screen Recording.

macOS 27.3 removed drag and drop from the privacy lists. On 27.2 and earlier, the panel has a card that the user drags into the list. On 27.3 or later, it explains the **+** button instead and adds a **Copy App Path** button for the Go to Folder field (⇧⌘G).

Full Disk Access on 27.3 no longer lists apps by itself, and macOS stops every link to that page at the Privacy & Security list, on purpose. On 27.3 or later, the guide panel tells the user to click **Full Disk Access**, then **+**, add your app, and choose **Bypass System Protections**. The Local Network link also opens only the list, so its guide names the row to click.

A helper app inside another app, such as `Outer.app/Contents/Helpers/Helper.app`, needs its own grant when macOS opens it as its own app, but the **+** window shows only the outer app. The Full Disk Access guide then names both apps and adds a **Copy Path** button for the Go to Folder field.

The built-in status only checks whether protected files can be read, so it can read granted too early. Pass your own check as `allowed`; Settings then always opens, and the panel closes when your check returns true or the user closes Settings.

```swift
SamPermissions.shared.guide(.permission(.fullDiskAccess), from: buttonFrame) { hasFullDiskAccess() }
```

### Other Settings pages

Call `guide(_:from:)` to send the user to a page that is not a privacy pane. It opens the page and shows the guide panel under System Settings. The panel follows the window and closes when Settings closes or the status reads allowed.

| Page | Panel closes when |
| --- | --- |
| `.loginItems` | `SMAppService.mainApp` is enabled, or Settings closes |
| `.cameraExtensions` | `allowed` returns true, or Settings closes (macOS gives no status) |
| `.automation(target:)` | Apple Events to the target are allowed (checked without asking), or Settings closes |
| `.locationServices` | Location access is allowed, or Settings closes |
| `.localNetwork` | Settings closes (macOS gives no status) |
| `.notifications` | Notifications are allowed, or Settings closes |

```swift
SamPermissions.shared.guide(.automation(target: "com.apple.finder"), from: buttonFrame)
```

Pass `allowed` when your app reads the status itself, such as an `SMAppService.daemon` helper that waits in Login Items. The panel checks it once a second instead of its own read and closes when it returns true.

```swift
SamPermissions.shared.guide(.loginItems, from: buttonFrame) { helper.status == .enabled }
```

## Credits

SamPermissions builds on [PermissionFlow](https://github.com/jaywcjlove/PermissionFlow) by jaywcjlove (MIT). PermissionFlow opens the right pane in System Settings and shows the user what to do.

## License

SamPermissions is released under the [MIT license](LICENSE).
