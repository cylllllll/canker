import ChargerKit
import ImageIO
import Observation
import SwiftUI
import UIKit

/// A screensaver picture: the imported source, how it is cropped to the
/// charger's square screen, and an optional vignette burned into the edges.
/// Crop and vignette follow Charker's `ModelScreenCrop` / `ModelScreenVignette`.
struct CoverArtwork: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    /// 0…1 position of the crop centre in the source, top-left origin.
    var centerX: Double = 0.5
    var centerY: Double = 0.5
    /// 1 shows the largest centred square; up to 4× closer.
    var zoom: Double = 1
    /// 0 turns the vignette off.
    var vignette: Double = 0.62
    /// The picture id the charger last accepted for this artwork, if pushed.
    var pushedPictureID: UInt32?

    static let maximumZoom = 4.0

    /// Clamps the crop so the square never leaves the picture.
    func clamped(for size: CGSize) -> CoverArtwork {
        var copy = self
        let width = max(size.width, 1), height = max(size.height, 1)
        copy.zoom = min(max(zoom.isFinite ? zoom : 1, 1), Self.maximumZoom)
        let side = min(width, height) / copy.zoom
        let halfX = side / width / 2, halfY = side / height / 2
        copy.centerX = min(max(centerX.isFinite ? centerX : 0.5, halfX), 1 - halfX)
        copy.centerY = min(max(centerY.isFinite ? centerY : 0.5, halfY), 1 - halfY)
        return copy
    }

    func sourceRect(for size: CGSize) -> CGRect {
        let crop = clamped(for: size)
        let side = min(size.width, size.height) / crop.zoom
        return CGRect(x: size.width * crop.centerX - side / 2, y: size.height * crop.centerY - side / 2, width: side, height: side)
    }
}

/// Up to four local screensavers — the charger holds four custom pictures.
@MainActor
@Observable
final class CoverLibrary {
    static let capacity = 4
    static let screenSide = 240

    private(set) var artworks: [CoverArtwork] = []
    /// Shown on the 3D model instead of the live readout, if set.
    var modelArtworkID: UUID? {
        didSet { UserDefaults.standard.set(modelArtworkID?.uuidString, forKey: "modelArtworkID") }
    }

    private var sources: [UUID: CGImage] = [:]
    private var renders: [UUID: CGImage] = [:]
    private let directory: URL

    init() {
        directory = (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory).appending(path: "Covers", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder().decode([CoverArtwork].self, from: data) {
            artworks = saved.filter { FileManager.default.fileExists(atPath: sourceURL($0.id).path) }
        }
        modelArtworkID = UserDefaults.standard.string(forKey: "modelArtworkID").flatMap(UUID.init(uuidString:))
        if let id = modelArtworkID, !artworks.contains(where: { $0.id == id }) { modelArtworkID = nil }
    }

    var isFull: Bool { artworks.count >= Self.capacity }

    // MARK: Editing

    /// Imports picture data (from Photos or Files), downscaled to at most 2048 px.
    @discardableResult
    func add(imageData: Data) -> CoverArtwork? {
        guard !isFull, let image = Self.downscaled(imageData) else { return nil }
        let artwork = CoverArtwork()
        guard let png = UIImage(cgImage: image).pngData() else { return nil }
        do { try png.write(to: sourceURL(artwork.id), options: .atomic) } catch { return nil }
        sources[artwork.id] = image
        artworks.append(artwork)
        save()
        return artwork
    }

    func update(_ artwork: CoverArtwork) {
        guard let index = artworks.firstIndex(where: { $0.id == artwork.id }) else { return }
        let size = source(for: artwork).map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: 1, height: 1)
        artworks[index] = artwork.clamped(for: size)
        renders[artwork.id] = nil
        save()
    }

    func remove(_ artwork: CoverArtwork) {
        artworks.removeAll { $0.id == artwork.id }
        sources[artwork.id] = nil
        renders[artwork.id] = nil
        try? FileManager.default.removeItem(at: sourceURL(artwork.id))
        if modelArtworkID == artwork.id { modelArtworkID = nil }
        save()
    }

    func markPushed(_ artwork: CoverArtwork, pictureID: UInt32) {
        guard let index = artworks.firstIndex(where: { $0.id == artwork.id }) else { return }
        artworks[index].pushedPictureID = pictureID
        save()
    }

    // MARK: Rendering

    func source(for artwork: CoverArtwork) -> CGImage? {
        if let cached = sources[artwork.id] { return cached }
        guard let data = try? Data(contentsOf: sourceURL(artwork.id)), let image = Self.downscaled(data) else { return nil }
        sources[artwork.id] = image
        return image
    }

    /// The exact 240×240 picture the charger will show.
    func rendered(_ artwork: CoverArtwork) -> CGImage? {
        if let cached = renders[artwork.id] { return cached }
        guard let source = source(for: artwork) else { return nil }
        let image = Self.render(source, crop: artwork)
        renders[artwork.id] = image
        return image
    }

    /// Baseline JPEG for the charger, as Charker encodes it (quality 0.85).
    func deviceJPEG(_ artwork: CoverArtwork) -> [UInt8]? {
        guard let image = rendered(artwork) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.85).map { [UInt8]($0) }
    }

    static func render(_ source: CGImage, crop: CoverArtwork) -> CGImage? {
        let side = CGFloat(screenSide)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: source.width, height: source.height)
        let rect = crop.sourceRect(for: size)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let cg = context.cgContext
            UIColor.black.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: side, height: side))
            cg.interpolationQuality = .high
            // Draw the whole source scaled so `rect` fills the square.
            let scale = side / rect.width
            let drawRect = CGRect(x: -rect.minX * scale, y: -rect.minY * scale, width: size.width * scale, height: size.height * scale)
            UIImage(cgImage: source).draw(in: drawRect)
            // Burned in, not overlaid: the panel shows these pixels and nothing else.
            if crop.vignette > 0.001 {
                let edge = UIColor.black.withAlphaComponent(min(max(crop.vignette, 0), 1))
                let colors = [edge.withAlphaComponent(0).cgColor, edge.cgColor] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0.45, 1]) {
                    let centre = CGPoint(x: side / 2, y: side / 2)
                    cg.drawRadialGradient(gradient, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: side * sqrt(2) / 2, options: [])
                }
            }
        }.cgImage
    }

    private static func downscaled(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // MARK: Storage

    private var indexURL: URL { directory.appending(path: "covers.json") }
    private func sourceURL(_ id: UUID) -> URL { directory.appending(path: "\(id.uuidString).png") }

    private func save() {
        if let data = try? JSONEncoder().encode(artworks) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}
