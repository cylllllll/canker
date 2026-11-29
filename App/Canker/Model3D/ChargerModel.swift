import ChargerKit
import ImageIO
import RealityKit
import SwiftUI
import UIKit

/// What the model's screen shows.
enum ModelScreenContent: Equatable {
    /// The live arc gauge, total and per-port readings, like the real screen.
    case live
    /// A screensaver picture (240×240), as it would appear on the charger.
    case picture(CGImage)

    static func == (lhs: ModelScreenContent, rhs: ModelScreenContent) -> Bool {
        switch (lhs, rhs) {
        case (.live, .live): true
        case (.picture(let a), .picture(let b)): a === b
        default: false
        }
    }
}

/// The official A2687 model (the same asset Charker uses, converted to USDZ by
/// `Scripts/glb2usdz`), driven by live telemetry: the screen decal is replaced
/// with live readings or a screensaver, delivering ports glow yellow, and
/// attached ports get a plugged-in cable.
@MainActor
final class ChargerModel {
    let root = Entity()
    private(set) var isLoaded = false

    private var screen: ModelEntity?
    private var screenBaseScale: SIMD3<Float> = .one
    private var screenBasePosition: SIMD3<Float> = .zero
    private var screenTexture: TextureResource?
    private var screenKey = ""
    private var portGlows: [ModelEntity] = []
    private var cables: [Entity] = []
    private var cableBands: [ModelEntity] = []

    /// Port sockets in model space, from Charker's `ChargerSceneMetrics`.
    static let ports: [(position: SIMD3<Float>, normal: SIMD3<Float>, cableEnd: SIMD3<Float>)] = [
        ([0.00556, 0.01091, 0.03208], simd_normalize([0.053, 0.003, 0.999]), [-0.014, -0.095, 0.058]),
        ([0.00564, -0.00128, 0.03211], simd_normalize([0.053, 0.003, 0.999]), [0.006, -0.095, 0.055]),
        ([0.00597, -0.01396, 0.03214], simd_normalize([0.054, 0.004, 0.999]), [0.026, -0.095, 0.052]),
    ]
    static let cameraTarget: SIMD3<Float> = [0.0035, -0.006, 0.001]
    static let screenCanvas = CGSize(width: 960, height: 400)
    private static let customScreenScale: Float = 1.18
    private static let customScreenOffset: SIMD3<Float> = [-0.00028, 0, 0.0018]

    private static var template: Entity?
    private static var environment: EnvironmentResource?

    // MARK: Loading

    func load() async {
        guard !isLoaded else { return }
        if Self.template == nil {
            guard let url = Bundle.main.url(forResource: "A2687", withExtension: "usdz"),
                  let entity = try? await Entity(contentsOf: url) else { return }
            Self.template = entity
        }
        guard let template = Self.template else { return }
        let model = template.clone(recursive: true)
        root.addChild(model)

        Self.restyle(model)

        if let topGlass = model.findEntity(named: "TopGlass") {
            // One continuous black glass cover, as on the real charger.
            var glass = PhysicallyBasedMaterial()
            glass.baseColor = .init(tint: UIColor(white: 0.015, alpha: 1))
            glass.roughness = 0.12
            glass.metallic = 0.0
            glass.clearcoat = .init(floatLiteral: 1.0)
            glass.clearcoatRoughness = .init(floatLiteral: 0.05)
            Self.forEachModel(in: topGlass) { entity in
                let count = max(1, entity.model?.materials.count ?? 1)
                entity.model?.materials = Array(repeating: glass, count: count)
            }
        }
        if let screenEntity = model.findEntity(named: "Screen"), let target = Self.firstModel(in: screenEntity) {
            screen = target
            screenBaseScale = target.scale
            screenBasePosition = target.position
        }

        for (index, port) in Self.ports.enumerated() {
            root.addChild(makePortGlow(at: port.position, normal: port.normal))
            let cable = makeCable(index: index, port: port)
            cable.isEnabled = false
            root.addChild(cable)
            cables.append(cable)
        }

        await loadLighting()
        isLoaded = true
    }

    private func loadLighting() async {
        if Self.environment == nil {
            let image = Bundle.main.url(forResource: "A2687", withExtension: "hdr")
                .flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
                .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
            if let image {
                Self.environment = try? await EnvironmentResource(equirectangular: image)
            }
        }
        if let environment = Self.environment {
            root.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: -0.2))
            Self.forEachModel(in: root) { entity in
                entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: root))
            }
        }
        let key = DirectionalLight()
        key.light.intensity = 500
        key.look(at: .zero, from: [0.1, 0.25, 0.2], relativeTo: nil)
        root.addChild(key)
    }

    // MARK: Materials

    /// The GLB's metallic-roughness texture and decal transparency do not
    /// survive the USDZ conversion, so the parts the eye reads first are
    /// re-materialised here: space-grey aluminium, dark port panel, and
    /// transparent printed decals.
    private static func restyle(_ model: Entity) {
        func pbr(_ white: CGFloat, metal: Float, rough: Float) -> PhysicallyBasedMaterial {
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(tint: UIColor(white: white, alpha: 1))
            material.metallic = .init(floatLiteral: metal)
            material.roughness = .init(floatLiteral: rough)
            return material
        }
        let overrides: [String: RealityKit.Material] = [
            "n2_51996041": pbr(0.40, metal: 1, rough: 0.34),    // aluminium shell
            "n5_52143797": pbr(0.40, metal: 1, rough: 0.34),    // aluminium shell, lower
            "n3_52229558": pbr(0.10, metal: 0.2, rough: 0.55),  // port surround
            "n4_52200989": pbr(0.07, metal: 0.1, rough: 0.45),  // port face plate
            "n18_group2_polySurface41": pbr(0.35, metal: 1, rough: 0.25), // port shells
            "n19_group3_polySurface121": {                      // port tongues, original blue
                var tongue = PhysicallyBasedMaterial()
                tongue.baseColor = .init(tint: UIColor(red: 0.27, green: 0.64, blue: 0.84, alpha: 1))
                tongue.roughness = 0.2
                return tongue
            }(),
        ]
        // Printed decals: the bundled texture (with its alpha) and the
        // brightness of the print on the real charger.
        let decals: [String: (file: String, brightness: CGFloat)] = [
            "n10____4_4x": ("decal-side-a", 0.30), "n11____3_4x": ("decal-side-b", 0.30),
            "n12____2_4x": ("decal-ports", 0.70), "n13____8_4x": ("decal-frame", 0.45),
            "n14____7_4x": ("decal-bottom", 0.40), "n17____5_4x": ("decal-ring", 0.95),
        ]
        forEachModel(in: model) { entity in
            let count = max(1, entity.model?.materials.count ?? 1)
            if let material = overrides[entity.name] {
                entity.model?.materials = Array(repeating: material, count: count)
            } else if let decal = decals[entity.name] {
                guard let texture = decalTexture(decal.file) else {
                    entity.isEnabled = false
                    return
                }
                var material = UnlitMaterial()
                material.color = .init(tint: UIColor(white: decal.brightness, alpha: 1), texture: .init(texture))
                material.blending = .transparent(opacity: .init(floatLiteral: 1))
                entity.model?.materials = Array(repeating: material, count: count)
            }
        }
    }

    private static func decalTexture(_ name: String) -> TextureResource? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return try? TextureResource(image: image, options: .init(semantic: .color))
    }

    // MARK: Parts

    private func makePortGlow(at position: SIMD3<Float>, normal: SIMD3<Float>) -> ModelEntity {
        let glow = ModelEntity(
            mesh: .generateBox(width: 0.0062, height: 0.0011, depth: 0.0004, cornerRadius: 0.0004),
            materials: [UnlitMaterial(color: .systemYellow)]
        )
        glow.position = position - normal * 0.0012
        glow.orientation = simd_quatf(from: [0, 0, 1], to: normal)
        glow.isEnabled = false
        portGlows.append(glow)
        return glow
    }

    private func makeCable(index: Int, port: (position: SIMD3<Float>, normal: SIMD3<Float>, cableEnd: SIMD3<Float>)) -> Entity {
        let group = Entity()
        var plugMaterial = PhysicallyBasedMaterial()
        plugMaterial.baseColor = .init(tint: UIColor(white: 0.14, alpha: 1))
        plugMaterial.roughness = 0.55
        var cordMaterial = PhysicallyBasedMaterial()
        cordMaterial.baseColor = .init(tint: UIColor(white: 0.12, alpha: 1))
        cordMaterial.roughness = 0.7

        let plugLength: Float = 0.016
        let plug = ModelEntity(
            mesh: .generateBox(width: 0.0092, height: 0.0042, depth: plugLength, cornerRadius: 0.0019),
            materials: [plugMaterial]
        )
        plug.position = port.position + port.normal * (plugLength / 2 + 0.0004)
        plug.orientation = simd_quatf(from: [0, 0, 1], to: port.normal)
        group.addChild(plug)

        // A charging band around the plug, lit while the port delivers.
        let band = ModelEntity(
            mesh: .generateBox(width: 0.0095, height: 0.0045, depth: 0.0010, cornerRadius: 0.0019),
            materials: [UnlitMaterial(color: .systemYellow)]
        )
        band.position = port.position + port.normal * 0.0016
        band.orientation = plug.orientation
        band.isEnabled = false
        group.addChild(band)
        cableBands.append(band)

        // Strain relief, then a cord falling away below the charger.
        let back = port.position + port.normal * (plugLength + 0.0004)
        let bend = back + port.normal * 0.012 + SIMD3<Float>(0, -0.008, 0)
        let segments: [(SIMD3<Float>, SIMD3<Float>, Float)] = [(back, bend, 0.0016), (bend, port.cableEnd, 0.0014)]
        for (start, end, radius) in segments {
            let direction = end - start
            let length = simd_length(direction)
            let cord = ModelEntity(mesh: .generateCylinder(height: length, radius: radius), materials: [cordMaterial])
            cord.position = (start + end) / 2
            cord.orientation = simd_quatf(from: [0, 1, 0], to: direction / length)
            group.addChild(cord)
        }
        return group
    }

    // MARK: Live state

    func update(telemetry: ChargerTelemetry?, screen content: ModelScreenContent) {
        guard isLoaded else { return }
        for port in A2687Port.allCases {
            let reading = telemetry?.port(port)
            let delivering = reading?.isDelivering ?? false
            let attached = reading?.isCableAttached ?? false
            cables[port.rawValue].isEnabled = attached
            cableBands[port.rawValue].isEnabled = attached && delivering
            portGlows[port.rawValue].isEnabled = delivering && !attached
        }
        updateScreen(telemetry: telemetry, content: content)
    }

    private func updateScreen(telemetry: ChargerTelemetry?, content: ModelScreenContent) {
        guard let screen else { return }
        let watts = A2687Port.allCases.map { port in
            telemetry?.port(port).map { $0.isOn ? $0.power : 0 } ?? 0
        }
        let key: String
        let image: CGImage?
        switch content {
        case .live:
            key = "live:" + watts.map { String(format: "%.1f", $0) }.joined(separator: ",") + (telemetry == nil ? "-" : "+")
            guard key != screenKey else { return }
            let renderer = ImageRenderer(content: LiveScreenArt(watts: watts, connected: telemetry != nil))
            renderer.proposedSize = ProposedViewSize(Self.screenCanvas)
            renderer.scale = 1
            renderer.isOpaque = false
            image = renderer.cgImage
            screen.scale = screenBaseScale
            screen.position = screenBasePosition
        case .picture(let picture):
            key = "picture:\(ObjectIdentifier(picture).hashValue)"
            guard key != screenKey else { return }
            image = Self.screenCanvasImage(for: picture)
            screen.scale = screenBaseScale * Self.customScreenScale
            screen.position = screenBasePosition + screen.orientation.act(Self.customScreenOffset)
        }
        screenKey = key
        guard let image else { return }
        do {
            if let screenTexture {
                try screenTexture.replace(withImage: image, options: .init(semantic: .color))
            } else {
                let texture = try TextureResource(image: image, options: .init(semantic: .color))
                screenTexture = texture
                var material = UnlitMaterial()
                material.color = .init(tint: .white, texture: .init(texture))
                material.blending = .transparent(opacity: .init(floatLiteral: 1))
                let count = max(1, screen.model?.materials.count ?? 1)
                screen.model?.materials = Array(repeating: material, count: count)
            }
        } catch {}
    }

    /// Places a square picture in the middle of the decal's wide canvas.
    private static func screenCanvasImage(for picture: CGImage) -> CGImage? {
        let size = screenCanvas
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let side = size.height
            let rect = CGRect(x: (size.width - side) / 2, y: 0, width: side, height: side)
            UIBezierPath(roundedRect: rect, cornerRadius: side * 0.06).addClip()
            UIImage(cgImage: picture).draw(in: rect)
        }.cgImage
    }

    // MARK: Helpers

    private static func forEachModel(in entity: Entity, _ body: (ModelEntity) -> Void) {
        if let model = entity as? ModelEntity { body(model) }
        for child in entity.children { forEachModel(in: child, body) }
    }

    private static func firstModel(in entity: Entity) -> ModelEntity? {
        if let model = entity as? ModelEntity, model.model != nil { return model }
        for child in entity.children {
            if let found = firstModel(in: child) { return found }
        }
        return nil
    }
}

/// The live readout drawn onto the screen decal's 960×400 canvas: the same
/// layout as the stock graphic (arc, total, C1–C3), in the app's colours.
private struct LiveScreenArt: View {
    let watts: [Double]
    let connected: Bool

    var body: some View {
        let total = watts.reduce(0, +)
        ZStack {
            Color.clear
            ZStack {
                Circle()
                    .trim(from: 0.1, to: 0.9)
                    .stroke(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: 30, lineCap: .butt))
                Circle()
                    .trim(from: 0.1, to: 0.1 + 0.8 * min(total / 160, 1))
                    .stroke(Color.yellow, style: StrokeStyle(lineWidth: 30, lineCap: .butt))
            }
            .rotationEffect(.degrees(90))
            .frame(width: 344, height: 344)
            .position(x: 480, y: 222)

            Text(connected ? String(format: "%.2f", total) : "--.--")
                .font(.system(size: 76, weight: .regular, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .position(x: 480, y: 212)

            ForEach(0..<3, id: \.self) { index in
                Text(verbatim: "C\(index + 1)")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(watts[index] > 0.5 ? Color.yellow : Color.white.opacity(0.45))
                    .position(x: [326, 480, 628][index], y: 370)
            }
        }
        .frame(width: 960, height: 400)
    }
}

/// The interactive model: drag to orbit, pinch to zoom, double-tap to reset.
struct ChargerModelView: View {
    var telemetry: ChargerTelemetry?
    var screen: ModelScreenContent = .live

    @State private var model = ChargerModel()
    @State private var camera = PerspectiveCamera()
    @State private var orbit = Orbit.home
    @State private var loaded = false
    @GestureState private var drag: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1

    struct Orbit: Equatable {
        /// Degrees around the vertical axis, measured from the port face.
        var theta: Float
        /// Degrees down from straight above.
        var phi: Float
        var distance: Float

        static let home = Orbit(theta: 29.77, phi: 64.91, distance: 0.21)
    }

    var body: some View {
        RealityView { content in
            content.add(model.root)
            camera.camera.fieldOfViewInDegrees = 26
            content.add(camera)
            placeCamera()
            await model.load()
            model.update(telemetry: telemetry, screen: screen)
            loaded = true
        } update: { _ in
            placeCamera()
            model.update(telemetry: telemetry, screen: screen)
        }
        .opacity(loaded ? 1 : 0)
        .overlay {
            if !loaded { ProgressView() }
        }
        .animation(.smooth, value: loaded)
        .gesture(
            DragGesture(minimumDistance: 4)
                .updating($drag) { value, state, _ in state = value.translation }
                .onEnded { value in orbit = Self.apply(drag: value.translation, pinch: 1, to: orbit) }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { value in orbit = Self.apply(drag: .zero, pinch: value.magnification, to: orbit) }
        )
        .onTapGesture(count: 2) {
            withAnimation(.smooth) { orbit = .home }
        }
        .accessibilityElement()
        .accessibilityLabel("Charger Model")
        .accessibilityValue(A2687Port.allCases.filter { telemetry?.port($0)?.isDelivering ?? false }.map(\.label).joined(separator: ", "))
    }

    private static func apply(drag: CGSize, pinch: CGFloat, to orbit: Orbit) -> Orbit {
        var next = orbit
        next.theta -= Float(drag.width) * 0.45
        next.phi = min(150, max(12, orbit.phi - Float(drag.height) * 0.35))
        next.distance = min(0.36, max(0.1, orbit.distance / Float(max(pinch, 0.2))))
        return next
    }

    private func placeCamera() {
        let current = Self.apply(drag: drag, pinch: pinch, to: orbit)
        let theta = current.theta * .pi / 180
        let phi = current.phi * .pi / 180
        let offset = SIMD3<Float>(
            current.distance * sin(phi) * sin(theta),
            current.distance * cos(phi),
            current.distance * sin(phi) * cos(theta)
        )
        camera.look(at: ChargerModel.cameraTarget, from: ChargerModel.cameraTarget + offset, relativeTo: nil)
    }
}
