
import Cocoa

class DaemonManager {
    static let shared = DaemonManager()
    let appGroup = "group.com.developer180527.FinderNewFile"
    
    func setupSharedContainerDefaults() {
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            print("CRITICAL ERROR: App Group identifier mapping setup invalid.")
            return
        }
        
        let templatesDirectory = groupURL.appendingPathComponent("Templates", isDirectory: true)
        let configURL = groupURL.appendingPathComponent("templates_config.json")
        
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: templatesDirectory.path) {
            try? fileManager.createDirectory(at: templatesDirectory, withIntermediateDirectories: true, attributes: nil)
        }
        
        // Setup base dynamic format indexes if missing
        if !fileManager.fileExists(atPath: configURL.path) {
            let defaultFormats = [
                "txt": "Text Document (.txt)",
                "docx": "Word Document (.docx)",
                "xlsx": "Excel Spreadsheet (.xlsx)",
                "pptx": "PowerPoint Presentation (.pptx)"
            ]
            if let data = try? JSONSerialization.data(withJSONObject: defaultFormats, options: .prettyPrinted) {
                try? data.write(to: configURL)
            }
            
            // Generate empty structural binaries for the Microsoft Format frameworks
            // Note: True blank .docx/.xlsx are actually zip matrices, empty Data() works for raw file text/code formats
            try? Data().write(to: templatesDirectory.appendingPathComponent("txt.template"))
            try? Data().write(to: templatesDirectory.appendingPathComponent("docx.template"))
            try? Data().write(to: templatesDirectory.appendingPathComponent("xlsx.template"))
            try? Data().write(to: templatesDirectory.appendingPathComponent("pptx.template"))
        }
    }
    
    /// Call this from a button in your Settings Window Panel to add new user custom types
    func registerCustomUserTemplate(fileURL: URL, menuLabel: String) {
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else { return }
        let fileExtension = fileURL.pathExtension.lowercased()
        
        // 1. Copy raw data block framework into container
        let destTemplateURL = groupURL.appendingPathComponent("Templates/\(fileExtension).template")
        if let data = try? Data(contentsOf: fileURL) {
            try? data.write(to: destTemplateURL, options: .atomic)
        }
        
        // 2. Append mapping definition dictionary into config JSON matrix
        let configURL = groupURL.appendingPathComponent("templates_config.json")
        var currentFormats: [String: String] = [:]
        
        if let data = try? Data(contentsOf: configURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            currentFormats = json
        }
        
        currentFormats[fileExtension] = menuLabel
        
        if let dynamicData = try? JSONSerialization.data(withJSONObject: currentFormats, options: .prettyPrinted) {
            try? dynamicData.write(to: configURL)
        }
        
        // 3. Kick Finder to instantly adapt the custom UI context changes
        killallFinderExtension()
    }
    
    private func killallFinderExtension() {
        let task = Process()
        task.launchPath = "/usr/bin/killall"
        task.arguments = ["FinderNewFileExtension"]
        task.launch()
    }
}
