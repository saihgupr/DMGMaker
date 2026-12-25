import SwiftUI

@main
struct DMGMakerApp: App {
    @StateObject private var engine = DMGEngine()
    
    init() {
        let args = CommandLine.arguments
        if let appIdx = args.firstIndex(of: "--app"), appIdx + 1 < args.count,
           let nameIdx = args.firstIndex(of: "--name"), nameIdx + 1 < args.count {
            
            let appPath = args[appIdx + 1]
            let dmgName = args[nameIdx + 1]
            
            print("Running CLI Mode")
            print("App: \(appPath)")
            print("Volume Name: \(dmgName)")
            
            let appURL = URL(fileURLWithPath: appPath)
            
            // Optional flags
            func value(after flag: String) -> String? {
                guard let index = args.firstIndex(of: flag) else { return nil }
                guard index + 1 < args.count else { Self.fail("\(flag) needs a value") }
                return args[index + 1]
            }
            
            let backgroundURL = value(after: "--background").map { URL(fileURLWithPath: $0) }
            
            var blur = 0.0
            if let text = value(after: "--blur") {
                guard let percent = Double(text), (0...100).contains(percent) else {
                    Self.fail("--blur must be a number from 0 to 100, got \(text)")
                }
                guard backgroundURL != nil else { Self.fail("--blur requires --background") }
                blur = percent / 100
            }
            
            // Run on main actor because engine is @MainActor
            Task { @MainActor in
                if let backgroundURL, BackgroundRenderer(url: backgroundURL) == nil {
                    Self.fail("cannot read background image: \(backgroundURL.path)")
                }
                
                let engine = DMGEngine()
                engine.createDMG(appURL: appURL, backgroundURL: backgroundURL, outputName: dmgName, blur: blur)
                
                // Poll for completion
                while engine.isProcessing {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
                
                print("\(engine.statusMessage)")
                exit(engine.statusMessage.contains("Error") ? 1 : 0)
            }
        }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("Error: \(message)\n".utf8))
        exit(1)
    }

    var body: some Scene {
        WindowGroup {
            if CommandLine.arguments.contains("--app") {
                // Return a dummy view while CLI is running to satisfy SwiftUI
                Color.clear
                    .onAppear {
                        // The logic is in init() Task, but we need to stay alive
                    }
            } else {
                ContentView()
                    .frame(minWidth: 600, minHeight: 500)
                    .background(TransparentWindowView())
            }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
    }
}

struct TransparentWindowView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                window.isOpaque = false
                window.backgroundColor = .clear
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
            }
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
