import CharkerDraco
import Foundation
import GLTFKit2
import SceneKit

// Usage: glb2usdz <in.glb> <out.usdz>
let input = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
CharkerRegisterDracoDecompressor()

let asset = try GLTFAsset(url: input)
let source = GLTFSCNSceneSource(asset: asset)
guard let scene = source.defaultScene else { fatalError("no scene") }

// USD prim names must be identifiers; give the parts the app drives stable names.
let renames = ["资源 9@4x": "Screen", "51923734": "TopGlass"]
var counter = 0
scene.rootNode.enumerateHierarchy { node, _ in
    if let name = node.name, let new = renames[name] { node.name = new; return }
    counter += 1
    let safe = (node.name ?? "node").unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII ? Character($0) : "_" }
    node.name = "n\(counter)_" + String(safe)
}
func dump(_ node: SCNNode, _ depth: Int) {
    let materials = node.geometry?.materials.map { $0.name ?? "?" }.joined(separator: ",") ?? ""
    print(String(repeating: "  ", count: depth) + (node.name ?? "-") + (materials.isEmpty ? "" : "  [\(materials)]"))
    node.childNodes.forEach { dump($0, depth + 1) }
}
// Textures arrive as in-memory images, which the USDZ exporter cannot pack.
// Write each to a PNG next to the output and point the material at the file.
import AppKit
let textureDir = output.deletingLastPathComponent().appendingPathComponent("textures", isDirectory: true)
try? FileManager.default.createDirectory(at: textureDir, withIntermediateDirectories: true)
var written: [ObjectIdentifier: URL] = [:]
var textureIndex = 0
func externalize(_ property: SCNMaterialProperty, _ label: String) {
    guard let contents = property.contents else { return }
    var cg: CGImage?
    if let image = contents as? NSImage { cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) }
    else if CFGetTypeID(contents as CFTypeRef) == CGImage.typeID { cg = (contents as! CGImage) }
    guard let cg else {
        print("  ? \(label): \(type(of: contents))")
        return
    }
    let key = ObjectIdentifier(cg)
    if let url = written[key] { property.contents = url; return }
    textureIndex += 1
    let url = textureDir.appendingPathComponent("tex\(textureIndex)_\(label).png")
    let rep = NSBitmapImageRep(cgImage: cg)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
    written[key] = url
    property.contents = url
}
scene.rootNode.enumerateHierarchy { node, _ in
    for material in node.geometry?.materials ?? [] {
        externalize(material.diffuse, "diffuse")
        externalize(material.normal, "normal")
        externalize(material.metalness, "metal")
        externalize(material.roughness, "rough")
        externalize(material.emission, "emission")
        externalize(material.transparent, "alpha")
        externalize(material.ambientOcclusion, "ao")
    }
}
print("textures written:", textureIndex)
dump(scene.rootNode, 0)
let (min, max) = scene.rootNode.boundingBox
print("bounds", min, max)
let ok = scene.write(to: output, options: nil, delegate: nil, progressHandler: nil)
print("written", ok)
