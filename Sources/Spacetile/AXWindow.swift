import AppKit
import SpacetileCore
import CSkyLight

/// One window of another app, reached through the Accessibility API.
/// The handle stays valid after the window leaves the current Space (Phase 0 result),
/// which is what lets hidden Spaces be laid out.
struct AXWindow {
    let id: WindowID
    let pid: pid_t
    let element: AXUIElement

    init?(_ element: AXUIElement, pid: pid_t) {
        var id: CGWindowID = 0
        guard _AXUIElementGetWindow(element, &id) == .success, id != 0 else { return nil }
        self.id = id
        self.pid = pid
        self.element = element
    }

    var appName: String { NSRunningApplication(processIdentifier: pid)?.localizedName ?? "" }
    var bundleID: String { NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? appName }
    var title: String { element.value(of: kAXTitleAttribute) ?? "" }

    /// Standard, visible windows are the only ones laid out; dialogs, sheets, palettes and minimised
    /// windows are left alone. `WindowKind.classify` then decides between tiling and floating.
    var isLaidOut: Bool {
        element.value(of: kAXRoleAttribute) == kAXWindowRole as String
            && element.value(of: kAXSubroleAttribute) == kAXStandardWindowSubrole as String
            && element.value(of: kAXMinimizedAttribute) != true
            && element.value(of: "AXFullScreen") != true
    }

    /// The buttons and settable attributes that tell a document window from a panel or popup.
    var traits: WindowTraits {
        func settable(_ attribute: String) -> Bool {
            var value: DarwinBoolean = false
            AXUIElementIsAttributeSettable(element, attribute as CFString, &value)
            return value.boolValue
        }
        let zoom: AXUIElement? = element.value(of: kAXZoomButtonAttribute)
        let title: AXUIElement? = element.value(of: "AXTitleUIElement")
        return WindowTraits(bundleID: bundleID,
                            hasCloseButton: (element.value(of: kAXCloseButtonAttribute) as AXUIElement?) != nil,
                            hasFullScreenButton: (element.value(of: kAXFullScreenButtonAttribute) as AXUIElement?) != nil,
                            canZoom: zoom.map { $0.value(of: kAXEnabledAttribute) as Bool? ?? true } ?? false,
                            resizable: settable(kAXSizeAttribute), movable: settable(kAXPositionAttribute),
                            hasTitleElement: title != nil)
    }

    /// The window has more than one native tab: AppKit adds a tab group to the window while it does.
    var hasTabs: Bool {
        let children: [AXUIElement] = element.value(of: kAXChildrenAttribute) ?? []
        return children.contains { $0.value(of: kAXRoleAttribute) == kAXTabGroupRole as String }
    }

    /// The window shows more than one tab, native or the app's own. Safari draws its own, as tab
    /// buttons somewhere in its toolbar, so this looks further than `hasTabs` and costs more.
    var showsSeveralTabs: Bool {
        func search(_ element: AXUIElement, depth: Int) -> Bool {
            let children: [AXUIElement] = element.value(of: kAXChildrenAttribute) ?? []
            if children.count(where: { $0.value(of: kAXSubroleAttribute) == "AXTabButton" }) > 1 { return true }
            guard depth > 0 else { return false }
            return children.contains { child in
                let role: String? = child.value(of: kAXRoleAttribute)
                // A web page can have tab buttons of its own
                return role != "AXWebArea" && role != kAXScrollAreaRole && search(child, depth: depth - 1)
            }
        }
        return hasTabs || search(element, depth: 4)
    }

    /// The document the window shows, as a path, where the app reports one.
    var document: String? {
        guard let url: String = element.value(of: kAXDocumentAttribute) else { return nil }
        return URL(string: url)?.path(percentEncoded: false) ?? url
    }

    var frame: CGRect? {
        guard let position: AXValue = element.value(of: kAXPositionAttribute),
              let size: AXValue = element.value(of: kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero, extent = CGSize.zero
        AXValueGetValue(position, .cgPoint, &origin)
        AXValueGetValue(size, .cgSize, &extent)
        return CGRect(origin: origin, size: extent)
    }

    func setOrigin(_ point: CGPoint) {
        var origin = point
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
    }

    /// One step of an animation: a single position and size write, without reading the frame first.
    func step(to target: CGRect) {
        var origin = target.origin, size = target.size
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
    }

    /// Size, then position, then size again: shrinking first stops the window being pushed back
    /// on-screen at its old size, and the second size write lands a size the move had clamped.
    func setFrame(_ target: CGRect) {
        guard frame?.integral != target.integral else { return }
        var origin = target.origin, size = target.size
        let position = AXValueCreate(.cgPoint, &origin)!, extent = AXValueCreate(.cgSize, &size)!
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, extent)
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, extent)
    }
}

extension AXUIElement {
    func value<T>(of attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else { return nil }
        return value as? T
    }

    /// The app's menu item `matches` picks, searching each menu of its menu bar one level deep, as
    /// Move Tab to New Window sits in the Window or Tab menu.
    static func menuItem(of pid: pid_t, matching matches: (_ identifier: String?, _ title: String?) -> Bool) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        guard let bar: AXUIElement = app.value(of: kAXMenuBarAttribute) else { return nil }
        let titles: [AXUIElement] = bar.value(of: kAXChildrenAttribute) ?? []
        for title in titles {
            let menus: [AXUIElement] = title.value(of: kAXChildrenAttribute) ?? []
            for menu in menus {
                let items: [AXUIElement] = menu.value(of: kAXChildrenAttribute) ?? []
                if let item = items.first(where: { matches($0.value(of: kAXIdentifierAttribute), $0.value(of: kAXTitleAttribute)) }) {
                    return item
                }
            }
        }
        return nil
    }

    /// The windows of an app on the current Space.
    static func windows(of pid: pid_t) -> [AXWindow] {
        let app = AXUIElementCreateApplication(pid)
        let elements: [AXUIElement] = app.value(of: kAXWindowsAttribute) ?? []
        return elements.compactMap { AXWindow($0, pid: pid) }
    }
}
