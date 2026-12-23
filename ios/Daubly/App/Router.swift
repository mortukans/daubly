import Observation
import PhotosUI
import SwiftUI

/// Screens that are pushed on top of the gallery.
enum Route: Hashable {
    case easel(UUID)
    case finished(UUID)
    case printKit(UUID)
    case allPictures
    case settings
}

/// Where a new canvas starts.
enum PhotoSource {
    case picked(PhotosPickerItem)
    case image(UIImage)
}

/// One run through crop and studio.
struct Creation: Identifiable {
    let id = UUID()
    let source: PhotoSource
}

@MainActor
@Observable
final class Router {
    var path: [Route] = []
    var creation: Creation?

    func open(_ route: Route) { path.append(route) }

    func back() {
        if !path.isEmpty { path.removeLast() }
    }

    func home() { path = [] }

    func start(with source: PhotoSource) { creation = Creation(source: source) }

    /// Closes the converter and puts the new canvas on the easel.
    func finishCreation(showing id: UUID) {
        creation = nil
        path = [.easel(id)]
    }
}
