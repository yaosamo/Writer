// Renders every caption in scripts.json as a transparent PNG pill, sized for the clip.
// swift render-captions.swift <ios|mac> <out dir>   →   <out>/<lang>/<scene>-<n>.png
import SwiftUI
import AppKit

let args = CommandLine.arguments
let platform = args[1], out = URL(fileURLWithPath: args[2])
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let all = try! JSONSerialization.jsonObject(with: Data(contentsOf: here.appendingPathComponent("scripts.json"))) as! [String: [String: Any]]

// Measured from the original clips (1080 px wide)
let fontSize: CGFloat = platform == "ios" ? 45 : 35
let maxWidth: CGFloat = platform == "ios" ? 980 : 940

struct Pill: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .light, design: .monospaced))
            .foregroundStyle(Color(white: 0.91))
            .multilineTextAlignment(.center)
            .lineSpacing(fontSize * 0.15)
            .padding(.horizontal, fontSize * 0.9)
            .padding(.vertical, fontSize * 0.55)
            .background(RoundedRectangle(cornerRadius: fontSize * 1.05, style: .continuous).fill(Color(white: 0.085).opacity(0.86)))
            .frame(maxWidth: maxWidth)
            .fixedSize(horizontal: false, vertical: true)
    }
}

MainActor.assumeIsolated {
    for (lang, script) in all {
        let captions = (script["captions"] as! [String: Any])[platform] as! [String: [String]]
        let dir = out.appendingPathComponent(lang)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (scene, lines) in captions {
            for (i, line) in lines.enumerated() {
                let renderer = ImageRenderer(content: Pill(text: line).frame(width: maxWidth).fixedSize(horizontal: false, vertical: true))
                renderer.scale = 1
                renderer.isOpaque = false
                guard let image = renderer.cgImage else { continue }
                // Trim the transparent sides so the pill can be centred
                let rep = NSBitmapImageRep(cgImage: image)
                var minX = rep.pixelsWide, maxX = 0
                for x in 0..<rep.pixelsWide {
                    if (rep.colorAt(x: x, y: rep.pixelsHigh / 2)?.alphaComponent ?? 0) > 0.01 { minX = min(minX, x); maxX = max(maxX, x) }
                }
                let cropped = image.cropping(to: CGRect(x: minX, y: 0, width: max(1, maxX - minX + 1), height: image.height)) ?? image
                let png = NSBitmapImageRep(cgImage: cropped).representation(using: .png, properties: [:])!
                try! png.write(to: dir.appendingPathComponent("\(scene)-\(i).png"))
            }
        }
    }
}
print("rendered \(platform)")
