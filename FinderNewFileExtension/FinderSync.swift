import Cocoa
import FinderSync

class FinderSync: FIFinderSync {

    let finderSync = FIFinderSyncController.default()
    let appGroup = "group.com.developer180527.FinderNewFile"

    override init() {
        super.init()
        NSLog("Finder Extension Daemon Mode Initialized")

        var allowedURLs: [URL] = []

        // 1. Resolve the secure persistent Home folder bookmark from the daemon app
        if let defaults = UserDefaults(suiteName: appGroup),
           let bookmarkData = defaults.data(forKey: "sharedFolderBookmark") {
            do {
                var isStale = false
                let resolvedURL = try URL(
                    resolvingBookmarkData: bookmarkData,
                    options: .withSecurityScope,
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                )
                
                if resolvedURL.startAccessingSecurityScopedResource() {
                    allowedURLs.append(resolvedURL)
                    allowedURLs.append(resolvedURL.appendingPathComponent("Desktop", isDirectory: true).standardized)
                    allowedURLs.append(resolvedURL.appendingPathComponent("Documents", isDirectory: true).standardized)
                    allowedURLs.append(resolvedURL.appendingPathComponent("Downloads", isDirectory: true).standardized)
                    NSLog("Successfully unlocked workspaces via daemon bookmark!")
                }
            } catch {
                NSLog("Failed to map daemon bookmark: \(error)")
            }
        }

        // Fallback targeting if no bookmark exists yet
        if allowedURLs.isEmpty {
            let pw = getpwuid(getuid())
            if let homeCStr = pw?.pointee.pw_dir {
                let home = URL(fileURLWithPath: String(cString: homeCStr), isDirectory: true).standardized
                allowedURLs = [home.appendingPathComponent("Downloads", isDirectory: true).standardized]
            }
        }

        // FIX: Cast the array directly into a Set<URL>
        finderSync.directoryURLs = Set(allowedURLs)
        
        NSLog("Monitoring directories: \(finderSync.directoryURLs.map { $0.path })")
    }

    // MARK: - Directory Observation

    override func beginObservingDirectory(at url: URL) {
        NSLog("Begin observing directory: \(url.path)")
    }

    override func endObservingDirectory(at url: URL) {
        NSLog("Stopped observing: \(url.path)")
    }

    // MARK: - Menu Layout Generation

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let mainMenu = NSMenu(title: "")
        
        // 1. Create the structural nesting "New File" submenu root item
        let submenuRootItem = NSMenuItem(title: "New File", action: nil, keyEquivalent: "")
        let fileTypesMenu = NSMenu(title: "New File Types")
        
        // 2. Read dynamic templates configurations from our App Group shared container
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            return nil
        }
        
        let configURL = groupURL.appendingPathComponent("templates_config.json")
        var customTemplates: [String: String] = [:] // Extension : Label Display
        
        if let data = try? Data(contentsOf: configURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            customTemplates = json
        } else {
            // Built-in hardcoded fallbacks if config file isn't populated yet
            customTemplates = [
                "txt": "Text Document (.txt)",
                "docx": "Word Document (.docx)",
                "xlsx": "Excel Spreadsheet (.xlsx)",
                "pptx": "PowerPoint Presentation (.pptx)"
            ]
        }
        
        // 3. Dynamically populate the menu elements
        for (ext, displayLabel) in customTemplates.sorted(by: { $0.value < $1.value }) {
            let item = NSMenuItem(title: displayLabel, action: #selector(handleMenuAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = ext // Pass the extension type down via object context representation
            fileTypesMenu.addItem(item)
        }
        
        submenuRootItem.submenu = fileTypesMenu
        mainMenu.addItem(submenuRootItem)
        
        return mainMenu
    }

    // MARK: - Action Handlers

    @objc func handleMenuAction(_ sender: NSMenuItem) {
        guard let fileExtension = sender.representedObject as? String,
              let targetURL = finderSync.targetedURL() ?? finderSync.selectedItemURLs()?.first?.deletingLastPathComponent() else {
            return
        }

        let timestamp = Int(Date().timeIntervalSince1970)
        let fileURL = targetURL.appendingPathComponent("Untitled_\(timestamp).\(fileExtension)").standardized

        // Acquire cryptographic hardware access to target path block
        let standardTarget = targetURL.standardized
        let hasSecurityAccess = standardTarget.startAccessingSecurityScopedResource()
        defer { if hasSecurityAccess { standardTarget.stopAccessingSecurityScopedResource() } }

        // Locate template data source inside App Group shared space
        var templateData = Data()
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            let customTemplateURL = groupURL.appendingPathComponent("Templates/\(fileExtension).template")
            if let customData = try? Data(contentsOf: customTemplateURL) {
                templateData = customData
            }
        }

        // Write coordinated data frame past the App Sandbox daemon boundary
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        
        coordinator.coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordinationError) { coordinatedURL in
            do {
                try templateData.write(to: coordinatedURL, options: .atomic)
                NSLog("Dynamic file created successfully at: \(coordinatedURL.path)")
                FIFinderSyncController.default().setBadgeIdentifier("", for: coordinatedURL)
            } catch {
                NSLog("Sandbox write transaction deployment aborted: \(error.localizedDescription)")
            }
        }
    }
}
