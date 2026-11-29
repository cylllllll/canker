import ChargerKit
import RealityKit
import SwiftUI
import UIKit

/// An original, procedurally built 3D model of the 160W: an aluminium brick
/// with a black glass top, a live screen, a ring button and three USB-C ports
/// that light up yellow while they deliver power.
///
/// Built from primitives rather than shipped as a mesh: Anker's product renders
/// are their copyrighted assets, and a model made of live parts can show real
/// telemetry on its screen and ports.
@MainActor
final class ChargerModel {
    let root = Entity()

    private let screen = ModelEntity()
    private var screenTexture: TextureResource?
    private var tongues: [ModelEntity] = []
    private var glows: [PointLight] = []
    private var lastScreenKey = ""

    // Dimensions in metres, roughly the real charger's proportions.
    private static let width: Float = 0.044
    private static let height: Float = 0.052
    private static let depth: Float = 0.068
    private static let screenSize = CGSize(width: 680, height: 600)

    init() {
        build()
    }

    // MARK: Build

    private func build() {
        let w = Self.width, h = Self.height, d = Self.depth

        var aluminium = PhysicallyBasedMaterial()
        aluminium.baseColor = .init(tint: UIColor(red: 0.44, green: 0.45, blue: 0.47, alpha: 1))
        aluminium.metallic = 1.0
        aluminium.roughness = 0.42

        var glass = PhysicallyBasedMaterial()
        glass.baseColor = .init(tint: UIColor(white: 0.02, alpha: 1))
        glass.metallic = 0.0
        glass.roughness = 0.18
        glass.specular = 1.0
        glass.clearcoat = .init(floatLiteral: 1.0)

        var panelMaterial = PhysicallyBasedMaterial()
        panelMaterial.baseColor = .init(tint: UIColor(white: 0.16, alpha: 1))
        panelMaterial.metallic = 0.6
        panelMaterial.roughness = 0.5

        var slotMaterial = PhysicallyBasedMaterial()
        slotMaterial.baseColor = .init(tint: UIColor(white: 0.02, alpha: 1))
        slotMaterial.roughness = 0.8

        // Body.
        let body = ModelEntity(mesh: .generateBox(width: w, height: h, depth: d, cornerRadius: 0.007), materials: [aluminium])
        root.addChild(body)

        // Black glass top, sitting just proud of the body.
        let top = ModelEntity(
            mesh: .generateBox(width: w - 0.003, height: 0.002, depth: d - 0.003, cornerRadius: 0.005),
            materials: [glass]
        )
        top.position.y = h / 2 + 0.0004
        root.addChild(top)

        // Live screen on the rear part of the top.
        screen.model = ModelComponent(mesh: .generatePlane(width: 0.034, depth: 0.030, cornerRadius: 0.002), materials: [UnlitMaterial(color: .black)])
        screen.position = [0, h / 2 + 0.00145, -0.012]
        root.addChild(screen)

        // Ring button towards the front.
        var ringMaterial = UnlitMaterial(color: UIColor(white: 0.92, alpha: 1))
        ringMaterial.blending = .opaque
        let ring = ModelEntity(mesh: .generateCylinder(height: 0.0002, radius: 0.0052), materials: [ringMaterial])
        ring.position = [0.006, h / 2 + 0.00145, 0.019]
        root.addChild(ring)
        let ringHole = ModelEntity(mesh: .generateCylinder(height: 0.0003, radius: 0.0044), materials: [glass])
        ringHole.position = ring.position + [0, 0.00005, 0]
        root.addChild(ringHole)

        // Port panel on the front face.
        let panel = ModelEntity(mesh: .generateBox(width: 0.030, height: 0.046, depth: 0.002, cornerRadius: 0.005), materials: [panelMaterial])
        panel.position = [0, -0.001, d / 2]
        root.addChild(panel)

        let portHeights: [Float] = [0.012, -0.002, -0.016]
        for (index, y) in portHeights.enumerated() {
            let slot = ModelEntity(
                mesh: .generateBox(width: 0.0105, height: 0.0036, depth: 0.0016, cornerRadius: 0.0017),
                materials: [slotMaterial]
            )
            slot.position = [0, y, d / 2 + 0.0006]
            root.addChild(slot)

            let tongue = ModelEntity(
                mesh: .generateBox(width: 0.0068, height: 0.0010, depth: 0.0014, cornerRadius: 0.0004),
                materials: [Self.tongueMaterial(lit: false)]
            )
            tongue.position = [0, y, d / 2 + 0.0009]
            root.addChild(tongue)
            tongues.append(tongue)

            let label = ModelEntity(
                mesh: .generateText(
                    "C\(index + 1)", extrusionDepth: 0.0001,
                    font: .systemFont(ofSize: 0.0028, weight: .semibold), alignment: .center
                ),
                materials: [UnlitMaterial(color: UIColor(white: 0.55, alpha: 1))]
            )
            let bounds = label.visualBounds(relativeTo: nil)
            label.position = [-bounds.center.x, y - 0.0058 - bounds.center.y, d / 2 + 0.0011]
            root.addChild(label)

            let glow = PointLight()
            glow.light.color = .systemYellow
            glow.light.intensity = 0
            glow.light.attenuationRadius = 0.012
            glow.position = [0, y, d / 2 + 0.008]
            root.addChild(glow)
            glows.append(glow)
        }

        let key = DirectionalLight()
        key.light.intensity = 2800
        key.look(at: .zero, from: [0.12, 0.22, 0.18], relativeTo: nil)
        root.addChild(key)
        let fill = DirectionalLight()
        fill.light.intensity = 900
        fill.look(at: .zero, from: [-0.2, 0.05, 0.1], relativeTo: nil)
        root.addChild(fill)
    }

    /// Generating the environment is expensive, so it happens off the first frame.
    func loadLighting() async {
        guard let environment = try? await EnvironmentResource(equirectangular: Self.studioEnvironment()) else { return }
        root.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 1.2))
        for child in root.children {
            child.components.set(ImageBasedLightReceiverComponent(imageBasedLight: root))
        }
    }

    private static func tongueMaterial(lit: Bool) -> RealityKit.Material {
        if lit {
            return UnlitMaterial(color: .systemYellow)
        }
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(white: 0.30, alpha: 1))
        material.roughness = 0.6
        return material
    }

    /// A soft studio: dark surround with two broad softboxes, for the metal to reflect.
    private static func studioEnvironment() -> CGImage {
        let size = CGSize(width: 512, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size, format: {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            return format
        }())
        let image = renderer.image { context in
            let cg = context.cgContext
            let colors = [UIColor(white: 0.75, alpha: 1).cgColor, UIColor(white: 0.40, alpha: 1).cgColor, UIColor(white: 0.12, alpha: 1).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.5, 1])!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            cg.setFillColor(UIColor.white.cgColor)
            cg.fill(CGRect(x: 40, y: 30, width: 160, height: 80))
            cg.fill(CGRect(x: 290, y: 20, width: 180, height: 50))
            cg.setFillColor(UIColor(white: 0.5, alpha: 1).cgColor)
            cg.fill(CGRect(x: 0, y: 118, width: size.width, height: 6))
        }
        return image.cgImage!
    }

    // MARK: Live state

    func update(telemetry: ChargerTelemetry?) {
        for port in A2687Port.allCases {
            let reading = telemetry?.port(port)
            let lit = reading?.isDelivering ?? false
            tongues[port.rawValue].model?.materials = [Self.tongueMaterial(lit: lit)]
            glows[port.rawValue].light.intensity = lit ? 6 : 0
        }
        updateScreen(telemetry)
    }

    private func updateScreen(_ telemetry: ChargerTelemetry?) {
        let watts = A2687Port.allCases.map { port in
            telemetry?.port(port).map { $0.isOn ? $0.power : 0 } ?? 0
        }
        let key = watts.map { String(format: "%.1f", $0) }.joined(separator: ",") + (telemetry == nil ? "-" : "+")
        guard key != lastScreenKey else { return }
        lastScreenKey = key

        let renderer = ImageRenderer(content: ChargerScreen(watts: watts, connected: telemetry != nil))
        renderer.proposedSize = ProposedViewSize(Self.screenSize)
        renderer.scale = 1
        guard let image = renderer.cgImage else { return }
        do {
            if let screenTexture {
                try screenTexture.replace(withImage: image, options: .init(semantic: .color))
            } else {
                let texture = try TextureResource(image: image, options: .init(semantic: .color))
                screenTexture = texture
                var material = UnlitMaterial()
                material.color = .init(texture: .init(texture))
                screen.model?.materials = [material]
            }
        } catch {}
    }
}

/// What the charger's own screen shows: an arc gauge, the total, and each port.
private struct ChargerScreen: View {
    let watts: [Double]
    let connected: Bool

    var body: some View {
        let total = watts.reduce(0, +)
        ZStack {
            Color.black
            VStack(spacing: 26) {
                ZStack {
                    Circle()
                        .trim(from: 0.1, to: 0.9)
                        .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 26, lineCap: .round))
                        .rotationEffect(.degrees(90))
                    Circle()
                        .trim(from: 0.1, to: 0.1 + 0.8 * min(total / 160, 1))
                        .stroke(Color.yellow, style: StrokeStyle(lineWidth: 26, lineCap: .round))
                        .rotationEffect(.degrees(90))
                    VStack(spacing: 0) {
                        Text(connected ? String(format: "%.1f", total) : "--")
                            .font(.system(size: 96, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                        Text(verbatim: "W")
                            .font(.system(size: 40, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .frame(width: 330, height: 330)
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { index in
                        VStack(spacing: 4) {
                            Text(verbatim: "C\(index + 1)")
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                            Text(verbatim: String(format: "%.0fW", watts[index]))
                                .font(.system(size: 40, weight: .medium, design: .rounded).monospacedDigit())
                        }
                        .foregroundStyle(watts[index] > 0.5 ? Color.yellow : Color.white.opacity(0.4))
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(36)
        }
        .frame(width: 680, height: 600)
    }
}

/// The interactive model: drag to turn it.
struct ChargerModelView: View {
    var telemetry: ChargerTelemetry?
    @State private var model = ChargerModel()
    @State private var yaw: Float = -0.55
    @State private var pitch: Float = 0
    @GestureState private var drag: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RealityView { content in
            content.add(model.root)
            Task { await model.loadLighting() }
            let camera = PerspectiveCamera()
            camera.camera.fieldOfViewInDegrees = 30
            camera.look(at: [0, -0.003, 0], from: [0, 0.095, 0.16], relativeTo: nil)
            content.add(camera)
            model.update(telemetry: telemetry)
            applyRotation()
        } update: { _ in
            model.update(telemetry: telemetry)
            applyRotation()
        }
        .gesture(
            DragGesture(minimumDistance: 4)
                .updating($drag) { value, state, _ in state = value.translation }
                .onEnded { value in
                    yaw += Float(value.translation.width) * 0.01
                    pitch = max(-0.4, min(0.5, pitch + Float(value.translation.height) * 0.006))
                }
        )
        .accessibilityElement()
        .accessibilityLabel("Charger Model")
        .accessibilityValue(accessibilitySummary)
    }

    private func applyRotation() {
        let currentYaw = yaw + Float(drag.width) * 0.01
        let currentPitch = max(-0.4, min(0.5, pitch + Float(drag.height) * 0.006))
        model.root.orientation = simd_quatf(angle: currentPitch, axis: [1, 0, 0]) * simd_quatf(angle: currentYaw, axis: [0, 1, 0])
    }

    private var accessibilitySummary: String {
        let lit = A2687Port.allCases.filter { telemetry?.port($0)?.isDelivering ?? false }.map(\.label)
        return lit.joined(separator: ", ")
    }
}
