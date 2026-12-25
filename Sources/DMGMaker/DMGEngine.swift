import Foundation
import AppKit
import SwiftUI

@MainActor
class DMGEngine: ObservableObject {
    @Published var isProcessing = false
    @Published var statusMessage = ""
    
    private func generateBackground(appName: String, size: NSSize, customBackground: NSImage?) -> NSImage {
        let view = DMGBackgroundView(appName: appName, appsIconPath: nil, customBackground: customBackground)
            .frame(width: size.width, height: size.height)
        
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0 // High DPI
        
        if let cgImage = renderer.cgImage {
            return NSImage(cgImage: cgImage, size: size)
        }
        
        // Fallback
        return NSImage(size: size)
    }
    
    func createDMG(appURL: URL, backgroundURL: URL?, outputName: String, blur: Double = 0) {
        isProcessing = true
        statusMessage = "Preparing staging area..."
        
        // Find create-dmg
        var createDmgPath: String?
        
        // 1. Check for bundled version first (Resources/create-dmg/create-dmg)
        if let bundledURL = Bundle.module.url(forResource: "create-dmg", withExtension: nil, subdirectory: "create-dmg") {
            createDmgPath = bundledURL.path
        }
        
        // 2. Fallback to system paths if bundled not found
        if createDmgPath == nil {
            let paths = ["/opt/homebrew/bin/create-dmg", "/usr/local/bin/create-dmg"]
            for path in paths {
                if FileManager.default.fileExists(atPath: path) {
                    createDmgPath = path
                    break
                }
            }
        }
        
        guard let binPath = createDmgPath else {
            statusMessage = "Error: create-dmg not found. Please install via brew."
            isProcessing = false
            return
        }
        
        let fileManager = FileManager.default
        let tempDir = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let outputDMG = appURL.deletingLastPathComponent().appendingPathComponent("\(outputName).dmg")
        
        do {
            // 1. Create Staging & Asset Directory
            try fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let assetsDir = tempDir.deletingLastPathComponent().appendingPathComponent("\(UUID().uuidString)-assets")
            try fileManager.createDirectory(at: assetsDir, withIntermediateDirectories: true)
            
            // 2. Prepare App in staging (Copy instead of symlink for better icon handling)
            let appName = appURL.lastPathComponent
            let stagingAppURL = tempDir.appendingPathComponent(appName)
            try fileManager.copyItem(at: appURL, to: stagingAppURL)
            
            // 2b. Check for Fix Security script next to the app
            let securityFixName = "Fix Security.command"
            let securityFixURL = appURL.deletingLastPathComponent().appendingPathComponent(securityFixName)
            var hasSecurityFix = false
            if fileManager.fileExists(atPath: securityFixURL.path) {
                try? fileManager.copyItem(at: securityFixURL, to: tempDir.appendingPathComponent(securityFixName))
                hasSecurityFix = true
            }
            
            // 3. Generate Background with Arrow (Outside staging to avoid duplication)
            let bgPath = assetsDir.appendingPathComponent("background.png")
            // Increased height to 600 for even more text room
            let bgImage = generateBackground(appName: outputName, size: NSSize(width: 600, height: 600), customBackground: backgroundURL.flatMap { BackgroundRenderer(url: $0)?.image(blur: blur) })
            if let tiffData = bgImage.tiffRepresentation, 
               let bitmap = NSBitmapImageRep(data: tiffData),
               let pngData = bitmap.representation(using: .png, properties: [:]) {
                try pngData.write(to: bgPath)
            }
            
            // 4. Create Applications Symlink 
            // We use a non-breaking space (Unicode 00A0) to make the name look like "Applications" 
            // but trick Finder into not adding the default dashed "halo" box.
            let appsDirName = "Applications\u{00A0}" 
            let appsSymlink = tempDir.appendingPathComponent(appsDirName)
            try fileManager.createSymbolicLink(at: appsSymlink, withDestinationURL: URL(fileURLWithPath: "/Applications"))
            
            // Hide extension explicitly
            try? fileManager.setAttributes([.extensionHidden: true], ofItemAtPath: appsSymlink.path)
            
            // Apply custom Applications folder icon
            if let customIconURL = Bundle.module.url(forResource: "applications-folder", withExtension: "png"),
               let customImage = NSImage(contentsOf: customIconURL) {
                NSWorkspace.shared.setIcon(customImage, forFile: appsSymlink.path, options: [])
            }
            
            statusMessage = "Building DMG..."
            
            // 5. Create DMG
            try? fileManager.removeItem(at: outputDMG)
            
            let process = Process()
            process.executableURL = URL(fileURLWithPath: binPath)
            
            var arguments = [
                "--volname", outputName,
                "--window-pos", "200", "120",
                "--window-size", "600", "600",
                "--icon-size", "128",
                "--icon", appName, "150", "253",
                "--icon", appsDirName, "450", "253",
                "--background", bgPath.path,
                "--hide-extension", appName,
                "--hide-extension", appsDirName
            ]
            
            if hasSecurityFix {
                arguments.append(contentsOf: ["--icon", securityFixName, "300", "430"])
            }
            
            arguments.append(contentsOf: [outputDMG.path, tempDir.path])
            process.arguments = arguments
            
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            
            process.terminationHandler = { _ in
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8) ?? ""
                let exitCode = process.terminationStatus
                
                // Cleanup staging & asset dirs
                try? FileManager.default.removeItem(at: tempDir)
                try? FileManager.default.removeItem(at: assetsDir)
                
                DispatchQueue.main.async {
                    self.isProcessing = false
                    if exitCode == 0 && FileManager.default.fileExists(atPath: outputDMG.path) {
                        self.statusMessage = "DMG created successfully"
                        NSWorkspace.shared.activateFileViewerSelecting([outputDMG])
                    } else {
                        print("DMG Creation Failed. Output:\n\(output)")
                        let cleanError = output.components(separatedBy: "\n")
                            .filter { !$0.isEmpty }
                            .last ?? "Unknown Error"
                        self.statusMessage = "Status \(exitCode): \(cleanError)"
                    }
                }
            }
            
            try process.run()
        } catch {
            statusMessage = "Error: \(error.localizedDescription)"
            isProcessing = false
            // Attempts to clean up both potential dirs
            try? fileManager.removeItem(at: tempDir)
            // Note: We don't have easy access to assetsDir here in the catch block if it failed early, 
            // but we'll try to keep it simple.
        }
    }
}
