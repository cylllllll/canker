import ChargerKit
import PhotosUI
import SwiftUI

/// Custom screensavers: up to four pictures, shown on the 3D model and pushed
/// to the charger's own screen.
struct ScreensaverListView: View {
    @Environment(CoverLibrary.self) private var library
    @State private var pick: PhotosPickerItem?
    @State private var importFailed = false

    var body: some View {
        List {
            Section {
                ForEach(library.artworks) { artwork in
                    NavigationLink {
                        ScreensaverEditorView(artworkID: artwork.id)
                    } label: {
                        HStack(spacing: 14) {
                            if let image = library.rendered(artwork) {
                                Image(decorative: image, scale: 1)
                                    .resizable()
                                    .frame(width: 56, height: 56)
                                    .clipShape(.rect(cornerRadius: 10))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                if library.modelArtworkID == artwork.id {
                                    Label("Shown on Model", systemImage: "cube")
                                        .font(.subheadline.weight(.semibold))
                                } else {
                                    Text("Screensaver")
                                        .font(.subheadline.weight(.semibold))
                                }
                                Text(artwork.pushedPictureID == nil ? "Not on the charger" : "Pushed to the charger")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    offsets.map { library.artworks[$0] }.forEach(library.remove)
                }

                if !library.isFull {
                    PhotosPicker(selection: $pick, matching: .images) {
                        Label("Add Screensaver", systemImage: "plus")
                    }
                }
            } header: {
                Text("Screensavers")
            } footer: {
                Text("The charger keeps four custom pictures. Pushing a fifth replaces one of them, and the charger does not say which. Pictures on the charger cannot be deleted from it.")
            }

            Section {
                Button {
                    library.modelArtworkID = nil
                } label: {
                    HStack {
                        Label("Live Readings on Model", systemImage: "gauge.with.dots.needle.67percent")
                            .foregroundStyle(Color.primary)
                        Spacer()
                        if library.modelArtworkID == nil {
                            Image(systemName: "checkmark").foregroundStyle(Color.chargeText)
                        }
                    }
                }
            } footer: {
                Text("Choose what the 3D charger’s screen shows on the Overview.")
            }
        }
        .navigationTitle("Screensavers")
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), library.add(imageData: data) != nil {
                } else {
                    importFailed = true
                }
                pick = nil
            }
        }
        .alert("That picture could not be imported.", isPresented: $importFailed) {
            Button("OK", role: .cancel) {}
        }
    }
}

/// Crop and vignette one screensaver, preview it on the model, push it.
struct ScreensaverEditorView: View {
    @Environment(CoverLibrary.self) private var library
    @Environment(ChargerStore.self) private var store
    let artworkID: UUID

    @State private var draft = CoverArtwork()
    @State private var dragStart: CoverArtwork?
    @State private var showingPush = false
    @State private var acknowledged = false

    private var artwork: CoverArtwork? { library.artworks.first { $0.id == artworkID } }

    var body: some View {
        let source = artwork.flatMap { library.source(for: $0) }
        let preview = source.flatMap { CoverLibrary.render($0, crop: draft) }
        Form {
            Section {
                ChargerModelView(telemetry: store.telemetry, screen: preview.map { .picture($0) } ?? .live)
                    .frame(height: 260)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                if let preview, let source {
                    Image(decorative: preview, scale: 1)
                        .resizable()
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 18))
                        .frame(maxWidth: 320)
                        .frame(maxWidth: .infinity)
                        .gesture(cropGesture(source: source))
                        .simultaneousGesture(zoomGesture(source: source))
                        .accessibilityLabel("Screensaver Preview")
                }
                LabeledContent("Zoom") {
                    Slider(value: $draft.zoom, in: 1...CoverArtwork.maximumZoom) { editing in
                        if !editing { commit() }
                    }
                    .frame(maxWidth: 200)
                }
                LabeledContent("Vignette") {
                    Slider(value: $draft.vignette, in: 0...1) { editing in
                        if !editing { commit() }
                    }
                    .frame(maxWidth: 200)
                }
            } header: {
                Text("Crop")
            } footer: {
                Text("Drag to move and pinch to zoom. The charger’s screen is 240 × 240 pixels.")
            }

            Section {
                Toggle("Show on Model", isOn: Binding(
                    get: { library.modelArtworkID == artworkID },
                    set: { library.modelArtworkID = $0 ? artworkID : nil }
                ))
            }

            Section {
                Button {
                    acknowledged = false
                    showingPush = true
                } label: {
                    Label("Push to Charger…", systemImage: "square.and.arrow.up.on.square")
                }
                .disabled(!store.phase.isReady || store.coverPushIsRunning)
                if artwork?.pushedPictureID != nil, store.lastCoverReference != nil {
                    Button("Show Again on Charger", systemImage: "arrow.clockwise") {
                        store.reselectLastCover()
                    }
                    .disabled(!store.phase.isReady || store.coverPushIsRunning)
                }
            } footer: {
                Text("Pushing takes about half a minute. Keep the charger nearby; charging is not interrupted.")
            }
        }
        .navigationTitle("Screensaver")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if let artwork { draft = artwork } }
        .sheet(isPresented: $showingPush) {
            PushCoverSheet(artworkID: artworkID, acknowledged: $acknowledged)
                .presentationDetents([.medium])
        }
    }

    private func commit() {
        guard let artwork else { return }
        var updated = draft
        updated.pushedPictureID = artwork.pushedPictureID
        library.update(updated)
        if let saved = library.artworks.first(where: { $0.id == artworkID }) { draft = saved }
    }

    private func cropGesture(source: CGImage) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let start = dragStart ?? draft
                dragStart = start
                let width = CGFloat(source.width), height = CGFloat(source.height)
                let side = min(width, height) / start.zoom
                let previewSide: CGFloat = 300
                var next = start
                next.centerX = start.centerX - value.translation.width / previewSide * side / width
                next.centerY = start.centerY - value.translation.height / previewSide * side / height
                draft = next.clamped(for: CGSize(width: width, height: height))
            }
            .onEnded { _ in
                dragStart = nil
                commit()
            }
    }

    private func zoomGesture(source: CGImage) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = dragStart ?? draft
                dragStart = start
                var next = start
                next.zoom = start.zoom * value.magnification
                draft = next.clamped(for: CGSize(width: source.width, height: source.height))
            }
            .onEnded { _ in
                dragStart = nil
                commit()
            }
    }
}

/// Confirms the irreversible push, then shows its progress.
private struct PushCoverSheet: View {
    @Environment(CoverLibrary.self) private var library
    @Environment(ChargerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let artworkID: UUID
    @Binding var acknowledged: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                switch store.coverPush {
                case .idle:
                    confirmation
                case .running(let progress):
                    VStack(spacing: 12) {
                        ProgressView(value: progress.fraction)
                            .tint(Color.charge)
                        Text(stageTitle(progress.stage))
                            .font(.headline)
                        Text(verbatim: "\(progress.chunksSent) / \(progress.chunkCount)")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button("Stop", role: .cancel) { store.cancelCoverPush() }
                            .buttonStyle(.glass)
                    }
                case .finished(let outcome):
                    Label("The charger is showing your screensaver.", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                        .onAppear {
                            if let artwork = library.artworks.first(where: { $0.id == artworkID }) {
                                library.markPushed(artwork, pictureID: outcome.pictureID)
                            }
                        }
                    Button("Done") {
                        store.dismissCoverPushResult()
                        dismiss()
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.charge)
                    .foregroundStyle(.black)
                case .failed(let detail):
                    Label("The push did not finish.", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(.orange)
                    Text(verbatim: detail)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Text("Some firmware only accepts pictures pushed by the official app.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Close") {
                        store.dismissCoverPushResult()
                        dismiss()
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding()
            .frame(maxHeight: .infinity)
            .navigationTitle("Push to Charger")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(store.coverPushIsRunning)
        }
    }

    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("This cannot be undone", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text("A picture pushed to the charger stays in its memory and cannot be deleted. Stopping partway does not remove what was already written.")
                .font(.subheadline)
            Toggle("I understand pushed pictures can’t be deleted", isOn: $acknowledged)
                .font(.subheadline)
            Button {
                guard let artwork = library.artworks.first(where: { $0.id == artworkID }),
                      let jpeg = library.deviceJPEG(artwork) else { return }
                store.pushCover(jpeg: jpeg)
            } label: {
                Text("Push").frame(maxWidth: .infinity).foregroundStyle(.black)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.charge)
            .controlSize(.large)
            .disabled(!acknowledged || !store.phase.isReady)
        }
    }

    private func stageTitle(_ stage: CoverTransferProgress.Stage) -> LocalizedStringKey {
        switch stage {
        case .idle, .selecting: "Preparing…"
        case .starting: "Starting transfer…"
        case .sending: "Sending picture…"
        case .verifying: "Checking the charger’s screen…"
        case .finished: "Done"
        }
    }
}
