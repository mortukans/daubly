import DaublyCore
import Foundation

/// One of our own pictures. The canvas was made by the same converter as the photos.
struct BuiltInPicture: Identifiable, Hashable, Decodable {
    let id: String
    let width: Int
    let height: Int
    let colors: Int
    let regions: Int
    let minutes: Int

    /// Translated through the string catalog, key "picture.<id>".
    var title: String { String(localized: String.LocalizationValue("picture." + id)) }
    /// The finished painting in the asset catalog.
    var imageName: String { "picture_" + id }
    /// The picture before it became a canvas, and the canvas with its numbers. Only bundled for the first one, for the onboarding.
    var photoName: String { "photo_" + id }
    var numbersName: String { "numbers_" + id }
    var ratio: Double { Double(max(1, width)) / Double(max(1, height)) }

    func loadCanvas() throws -> (canvas: PaintCanvas, data: Data) {
        guard let url = Bundle.main.url(forResource: id, withExtension: "daubly") else { throw CocoaError(.fileNoSuchFile) }
        let data = try Data(contentsOf: url)
        return (try CanvasCoding.decode(data), data)
    }
}

/// The shelf, in display order. Written by tools/make_pictures.py.
enum BuiltInPictures {
    static let all: [BuiltInPicture] = {
        guard let url = Bundle.main.url(forResource: "pictures", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([BuiltInPicture].self, from: data)) ?? []
    }()

    static func picture(id: String) -> BuiltInPicture? { all.first { $0.id == id } }

    /// The picture of the onboarding and the paywall.
    static var first: BuiltInPicture? { all.first }
}
