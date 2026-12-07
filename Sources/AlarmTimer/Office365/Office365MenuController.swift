import AppKit

/// The "Office 365" submenu: connect, sync status, sync now, disconnect, and app registration settings.
@MainActor
final class Office365MenuController: NSObject, NSMenuDelegate {
    private let auth: MicrosoftAuth
    private let sync: MeetingSync

    private let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter
    }()

    init(auth: MicrosoftAuth, sync: MeetingSync) {
        self.auth = auth
        self.sync = sync
    }

    func makeItem() -> NSMenuItem {
        let menu = NSMenu(title: "Office 365")
        menu.delegate = self
        menu.autoenablesItems = false
        let item = NSMenuItem(title: "Office 365", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    /// Rebuilt each time it opens so it shows the current sign-in and sync state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if auth.isSignedIn {
            addInfo(to: menu, "Signed in as \(auth.username ?? "Office 365")")
            addInfo(to: menu, statusText)
            menu.addItem(.separator())
            addAction(to: menu, "Sync Meetings Now", #selector(syncNow))
            addAction(to: menu, "Disconnect", #selector(disconnect))
        } else {
            addAction(to: menu, "Connect Office 365…", #selector(connect))
        }
        menu.addItem(.separator())
        addAction(to: menu, "App Registration…", #selector(editSettings))
    }

    private var statusText: String {
        switch sync.status {
        case .idle: "Not synced yet"
        case .syncing: "Syncing…"
        case .synced(let date, let count): "\(count) meeting\(count == 1 ? "" : "s") left today · synced \(timeFormatter.string(from: date))"
        case .failed(let message): "Sync failed: \(message)"
        }
    }

    private func addInfo(to menu: NSMenu, _ title: String) {
        menu.addItem(withTitle: title, action: nil, keyEquivalent: "").isEnabled = false
    }

    private func addAction(to menu: NSMenu, _ title: String, _ action: Selector) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }

    @objc private func connect() {
        guard auth.settings != nil || promptForSettings() else { return }
        Task {
            do {
                try await auth.signIn()
                sync.start()
            } catch Office365Error.cancelled {
                // The user closed the sign-in window; nothing to report.
            } catch {
                showError("Couldn't sign in to Office 365", error)
            }
        }
    }

    @objc private func syncNow() { sync.syncNow() }

    @objc private func disconnect() {
        auth.signOut()
        sync.stop()
    }

    @objc private func editSettings() { _ = promptForSettings() }

    /// Asks for the app registration's client ID and tenant. Returns false if cancelled.
    private func promptForSettings() -> Bool {
        let current = auth.settings
        let clientField = NSTextField(string: current?.clientID ?? "")
        clientField.placeholderString = "Application (client) ID"
        let tenantField = NSTextField(string: current?.tenant ?? Office365Settings.defaultTenant)
        tenantField.placeholderString = "common, organizations, or your tenant ID"
        let fields = NSStackView(views: [
            NSTextField(labelWithString: "Application (client) ID"), clientField,
            NSTextField(labelWithString: "Tenant"), tenantField,
        ])
        fields.orientation = .vertical
        fields.alignment = .leading
        fields.spacing = 4
        fields.frame = NSRect(x: 0, y: 0, width: 320, height: 96)
        for field in [clientField, tenantField] { field.widthAnchor.constraint(equalToConstant: 320).isActive = true }

        let alert = NSAlert()
        alert.messageText = "Office 365 App Registration"
        alert.informativeText = "Paste the IDs from your Microsoft Entra app registration (redirect URI \(Office365Settings.redirectURI)). See docs/office365-setup.md."
        alert.accessoryView = fields
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = clientField
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }

        let clientID = clientField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !clientID.isEmpty else { return false }
        let tenant = tenantField.stringValue.trimmingCharacters(in: .whitespaces)
        guard tenant.isEmpty || Office365Settings.isValidTenant(tenant) else {
            let invalid = NSAlert()
            invalid.messageText = "That tenant isn't valid"
            invalid.informativeText = "Use common, organizations, your tenant ID, or a domain like contoso.onmicrosoft.com."
            invalid.runModal()
            return false
        }
        let settings = Office365Settings(clientID: clientID, tenant: tenant.isEmpty ? Office365Settings.defaultTenant : tenant)
        if settings != current {
            disconnect()  // tokens belong to the old registration
            settings.save()
        }
        return true
    }

    private func showError(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
