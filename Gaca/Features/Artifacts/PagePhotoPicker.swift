import PhotosUI
import SwiftUI

/// The most photos a page can get from one "Choose Photos" (gaca-android PagePhotoPicker MAX_PICK).
private let maxPick = 10

/// The app's side of a page's `app.photos.add()`: the bridge calls `pick`, which shows the Take Photo / Choose Photo
/// dialog and waits for the person's choice. The page never sees the camera, the library or a file, only the ids
/// of what was uploaded (gaca/docs/artifact-photos.md, "What an app does for photo.add").
@MainActor @Observable
final class PagePhotoRequests {
    enum Stage { case asking, camera, library }

    struct Request {
        let multiple: Bool
        var stage: Stage = .asking
        let answer: CheckedContinuation<[UIImage?]?, Never>
    }

    private(set) var request: Request?

    var isBusy: Bool { request != nil }

    /// Suspends until the person picks or cancels (nil). Each picked photo is its image, or nil when it could not be
    /// read. Only one at a time: the caller checks `isBusy`.
    func pick(multiple: Bool) async -> [UIImage?]? {
        await withCheckedContinuation { continuation in
            request = Request(multiple: multiple, answer: continuation)
        }
    }

    func go(_ stage: Stage) { request?.stage = stage }

    /// Answers the waiting page; an empty pick counts as a cancel. Safe to call twice (the second is ignored).
    func finish(_ images: [UIImage?]?) {
        guard let r = request else { return }
        request = nil
        r.answer.resume(returning: images.flatMap { $0.isEmpty ? nil : $0 })
    }

    // Bindings for the three presentations; dismissing any of them without a result is a cancel.
    var askingBinding: Binding<Bool> { binding(.asking) }
    var cameraBinding: Binding<Bool> { binding(.camera) }
    var libraryBinding: Binding<Bool> { binding(.library) }

    private func binding(_ stage: Stage) -> Binding<Bool> {
        Binding(
            get: { self.request?.stage == stage },
            set: { shown in
                // The dialog closes on its own when a button is tapped; only a close that did not move on is a cancel.
                if !shown, self.request?.stage == stage {
                    // Let the button's action (which moves to the next stage) run first.
                    Task { @MainActor in if self.request?.stage == stage { self.finish(nil) } }
                }
            })
    }
}

extension View {
    /// Shows the page-photo dialog, camera and library for `requests`.
    func pagePhotoPicker(_ requests: PagePhotoRequests) -> some View {
        modifier(PagePhotoPickerModifier(requests: requests))
    }
}

private struct PagePhotoPickerModifier: ViewModifier {
    @Bindable var requests: PagePhotoRequests

    func body(content: Content) -> some View {
        let multiple = requests.request?.multiple ?? false
        content
            // iOS asks with its own confirmation dialog where Android shows a bottom sheet of two rows. It hangs
            // off an invisible point at the bottom of the page (the page can't say where its button is), so on
            // iOS 26 the popover rises from the bottom like an action sheet instead of pointing at the title.
            // Tapping outside it (or Cancel, where iOS shows one) answers the page with no photos.
            .overlay(alignment: .bottom) {
                Color.clear
                    .frame(width: 1, height: 1)
                    .confirmationDialog("Add a photo to this page", isPresented: requests.askingBinding, titleVisibility: .hidden) {
                        if CameraPicker.isAvailable {
                            Button("Take Photo") { requests.go(.camera) }
                        }
                        Button(multiple ? "Choose Photos" : "Choose Photo") { requests.go(.library) }
                        Button("Cancel", role: .cancel) { requests.finish(nil) }
                    }
            }
            .fullScreenCover(isPresented: requests.cameraBinding) {
                CameraPicker { image in requests.finish([image]) }
                    .ignoresSafeArea()
            }
            .sheet(isPresented: requests.libraryBinding) {
                LibraryPicker(limit: multiple ? maxPick : 1) { images in requests.finish(images) }
                    .ignoresSafeArea()
            }
    }
}

/// The system photo library (PHPicker): one callback with what was picked, empty when cancelled. Needs no
/// photo-library permission, because the picker runs outside the app.
struct LibraryPicker: UIViewControllerRepresentable {
    let limit: Int
    /// One entry per picked photo (nil when it could not be read); empty when cancelled.
    let onDone: ([UIImage?]) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = limit
        config.selection = .ordered
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onDone: ([UIImage?]) -> Void
        init(onDone: @escaping ([UIImage?]) -> Void) { self.onDone = onDone }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            let providers = results.map(\.itemProvider)
            let onDone = self.onDone
            Task { @MainActor in
                var images: [UIImage?] = []
                for provider in providers { images.append(await Self.load(provider)) }
                onDone(images)
            }
        }

        private static func load(_ provider: NSItemProvider) async -> UIImage? {
            guard provider.canLoadObject(ofClass: UIImage.self) else { return nil }
            return await withCheckedContinuation { continuation in
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    continuation.resume(returning: object as? UIImage)
                }
            }
        }
    }
}
