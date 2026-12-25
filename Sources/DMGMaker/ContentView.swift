import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var engine = DMGEngine()
    @State private var appURL: URL?
    @State private var appIcon: NSImage?
    @State private var backgroundURL: URL?
    @State private var dmgName: String = "My App"
    @State private var blurAmount: Double = 0
    @State private var backgroundRenderer: BackgroundRenderer?
    @State private var preview: NSImage?
    
    // Drag states for visual feedback
    @State private var isAppDropTargeted = false
    @State private var isBackgroundDropTargeted = false

    var body: some View {
        ZStack {
            // Background material
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            
            // Live DMG preview: anchored at the top and cropped like the Finder window
            if let preview {
                Image(nsImage: preview)
                    .resizable()
                    .frame(width: BackgroundRenderer.canvasSize.width,
                           height: BackgroundRenderer.canvasSize.height)
                    .frame(width: 600, height: 572, alignment: .top)
                    .clipped()
            }
            
            VStack(spacing: 22) {
                VStack(spacing: 8) {
                    Text("DMG Maker")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                }
                .previewBacking(preview != nil)
                .padding(.top, 16)
                
                HStack(spacing: 30) {
                    // App Drop Zone
                    DropSquare(
                        title: appURL?.lastPathComponent ?? "Drop .app bundle",
                        icon: "app.badge",
                        isSelected: appURL != nil,
                        appIcon: appIcon,
                        isTargeted: isAppDropTargeted
                    )
                    .previewBacking(preview != nil)
                    .onDrop(of: [.fileURL], isTargeted: $isAppDropTargeted) { providers in
                        handleAppDrop(providers: providers)
                    }
                    
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(.secondary.opacity(0.3))
                    
                    // Background Image Drop Zone
                    DropSquare(
                        title: backgroundURL?.lastPathComponent ?? "Custom Background",
                        icon: "photo.on.rectangle.angled",
                        isSelected: backgroundURL != nil,
                        isTargeted: isBackgroundDropTargeted
                    )
                    .previewBacking(preview != nil)
                    .onDrop(of: [.fileURL], isTargeted: $isBackgroundDropTargeted) { providers in
                        handleBackgroundDrop(providers: providers)
                    }
                }
                
                VStack(spacing: 16) {
                    HStack {
                        Text("Volume Name:")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                        TextField("My App", text: $dmgName)
                            .textFieldStyle(.plain)
                            .padding(8)
                            .background(Color.white.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .frame(width: 250)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.1), lineWidth: 1))
                    }
                    
                    HStack(spacing: 10) {
                        Text("Blur Image:")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                        Slider(value: $blurAmount, in: 0...1)
                            .frame(width: 210)
                        Text("\(Int((blurAmount * 100).rounded()))%")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                    .disabled(backgroundRenderer == nil)
                    
                    Button(action: createDMG) {
                        HStack {
                            if engine.isProcessing {
                                ProgressView()
                                    .controlSize(.small)
                                    .padding(.trailing, 5)
                            }
                            Text(engine.isProcessing ? "Processing..." : "Create DMG")
                                .fontWeight(.semibold)
                        }
                        .frame(width: 200, height: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                    .disabled(appURL == nil || engine.isProcessing)
                }
                .previewBacking(preview != nil)
                
                Text(engine.statusMessage)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(.secondary)
                    .frame(height: 20)
                    .previewBacking(preview != nil && !engine.statusMessage.isEmpty)
                    .padding(.bottom, 12)
            }
        }
        // 572 pt plus the title bar gives a 600 pt window, the same size as the DMG's
        .frame(width: 600, height: 572)
        .onChange(of: backgroundURL) { _, url in
            backgroundRenderer = url.flatMap { BackgroundRenderer(url: $0) }
            updatePreview()
        }
        .onChange(of: blurAmount) {
            updatePreview()
        }
    }
    
    private func updatePreview() {
        preview = backgroundRenderer?.image(blur: blurAmount)
    }
    
    private func handleAppDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
            guard let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            if url.pathExtension == "app" {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                DispatchQueue.main.async {
                    self.appURL = url
                    self.appIcon = icon
                    self.dmgName = url.deletingPathExtension().lastPathComponent
                }
            }
        }
        return true
    }
    
    private func handleBackgroundDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
            guard let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            let supported = ["png", "jpg", "jpeg", "tiff"]
            if supported.contains(url.pathExtension.lowercased()) {
                DispatchQueue.main.async {
                    self.backgroundURL = url
                }
            }
        }
        return true
    }
    
    private func createDMG() {
        guard let app = appURL else { return }
        engine.createDMG(appURL: app, backgroundURL: backgroundURL, outputName: dmgName, blur: blurAmount)
    }
}

private extension View {
    /// Frosted backing that keeps controls readable on top of the preview image.
    func previewBacking(_ isActive: Bool) -> some View {
        self
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background {
                if isActive {
                    RoundedRectangle(cornerRadius: 14).fill(.regularMaterial)
                }
            }
    }
}
