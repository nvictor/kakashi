import SwiftUI
import AppKit
import Carbon

@main
struct KakashiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates…") { delegate.updater.checkForUpdates() }
                }
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { delegate.openSettings() }.keyboardShortcut(",")
                }
                CommandGroup(after: .newItem) {
                    Button("Show Library") { delegate.openLibrary() }.keyboardShortcut("0")
                    Button("Quick Search") { delegate.toggle() }
                    Button("Reload Workflows") { delegate.model.reload() }.keyboardShortcut("r")
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    let updater = AppUpdater()
    private let panel = QuickPanel()
    private var library: NSWindow?
    private var settings: NSWindow?
    private var examples: NSWindow?
    private var hotKey: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    func applicationDidFinishLaunching(_ notification: Notification) {
        model.showBrowser = { [weak self] in self?.openLibrary() }
        model.showSettings = { [weak self] in self?.openSettings() }
        model.showExamplePicker = { [weak self] in self?.openExamplePicker() }
        model.closePanel = { [weak self] in self?.panel.orderOut(nil) }
        model.checkForUpdates = { [weak self] in self?.panel.orderOut(nil); self?.updater.checkForUpdates() }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, pointer in
            guard let pointer else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { Unmanaged<AppDelegate>.fromOpaque(pointer).takeUnretainedValue().toggle() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        registerShortcut()
        openLibrary()
    }
    func applicationDidBecomeActive(_ notification: Notification) { model.reload() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { openLibrary(); return true }
    // The quick search shortcut keeps working with the library window closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    /// Shows or hides quick search. Without a folder there is nothing to search, so the library opens instead.
    func toggle() {
        if panel.isVisible { panel.orderOut(nil); return }
        guard model.folder != nil else { openLibrary(); return }
        // A new root gives a focused, empty search field on every opening.
        let view = QuickPanelView(openInLibrary: { [weak self] workflow in
            guard let self else { return }
            self.model.query = ""; self.model.open(workflow); self.openLibrary()
        }, close: { [weak self] in self?.panel.orderOut(nil) })
        let host = NSHostingView(rootView: view.environmentObject(model))
        // The transparent title bar is not chrome here, so the content fills the whole panel.
        host.safeAreaRegions = []
        panel.contentView = host
        panel.present()
    }
    func openLibrary() {
        panel.orderOut(nil)
        if library == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 760), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.contentViewController = NSHostingController(rootView: LibraryView().environmentObject(model))
            // The sidebar extends under a unified toolbar; the title and actions sit over the detail column.
            window.title = "Kakashi"; window.toolbarStyle = .unified
            window.setContentSize(NSSize(width: 1080, height: 760))
            window.isReleasedWhenClosed = false; window.center(); window.setFrameAutosaveName("Library"); library = window
        }
        NSApp.activate(ignoringOtherApps: true); library?.makeKeyAndOrderFront(nil)
    }
    func openSettings() {
        panel.orderOut(nil)
        if settings == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 460), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Kakashi Settings"
            window.contentViewController = NSHostingController(rootView: PreferencesView(register: { [weak self] in self?.registerShortcut() }).environmentObject(model))
            window.isReleasedWhenClosed = false; window.center(); settings = window
        }
        NSApp.activate(ignoringOtherApps: true); settings?.makeKeyAndOrderFront(nil)
    }
    func openExamplePicker() {
        panel.orderOut(nil)
        guard model.folder != nil else { model.chooseFolder(); return }
        examples?.close()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 420), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Install Examples"
        window.contentViewController = NSHostingController(rootView: ExamplePickerView(close: { [weak window] in window?.close() }).environmentObject(model))
        window.isReleasedWhenClosed = false; window.center(); examples = window
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil)
    }
    func registerShortcut() {
        if let hotKey { UnregisterEventHotKey(hotKey) }; hotKey = nil
        let defaults = UserDefaults.standard
        let key = defaults.object(forKey: "shortcutKey") == nil ? UInt32(kVK_Space) : UInt32(defaults.integer(forKey: "shortcutKey"))
        let modifiers = defaults.object(forKey: "shortcutModifiers") == nil ? UInt32(optionKey | shiftKey) : UInt32(defaults.integer(forKey: "shortcutModifiers"))
        let result = RegisterEventHotKey(key, modifiers, EventHotKeyID(signature: 0x4B414B41, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        model.shortcutError = result == noErr ? nil : "Shortcut unavailable (\(result)). Choose another combination in Settings."
    }
}
