import CoreGraphics
import DaublyCore
import Foundation
import SwiftData
import UIKit

/// All changes to the paintings go through here.
@MainActor
struct PaintingLibrary {
    let context: ModelContext

    nonisolated static let thumbnailSide: CGFloat = 560

    /// Saves a new canvas. Encoding and the preview picture run off the main thread.
    func add(title: String, origin: PaintingOrigin, builtInID: String? = nil, art: CanvasArt, photo: CGImage?) async throws -> Painting {
        let parts: (canvas: Data, photo: Data?, thumbnail: Data?) = try await Task.detached(priority: .userInitiated) {
            let canvas: Data = try CanvasCoding.encode(art.canvas)
            let photoData: Data? = photo.flatMap { PhotoLoader.jpeg($0) }
            let empty = [Bool](repeating: false, count: art.canvas.regionCount)
            return (canvas, photoData, Self.thumbnail(art, painted: empty, brush: .round))
        }.value
        let painting = Painting(
            title: title, origin: origin, builtInID: builtInID, canvas: art.canvas, canvasData: parts.canvas, photoData: parts.photo,
            thumbnailData: parts.thumbnail
        )
        context.insert(painting)
        try save()
        return painting
    }

    /// An unfinished canvas of the same picture is used again instead of a second copy.
    func start(_ picture: BuiltInPicture) async throws -> Painting {
        let wanted: String? = picture.id
        let descriptor = FetchDescriptor<Painting>(predicate: #Predicate<Painting> { $0.builtInID == wanted })
        if let known = try context.fetch(descriptor).first(where: { !$0.isFinished }) { return known }
        let art: CanvasArt = try await Task.detached(priority: .userInitiated) { CanvasArt(try picture.loadCanvas().canvas) }.value
        return try await add(title: picture.title, origin: .builtIn, builtInID: picture.id, art: art, photo: nil)
    }

    func rename(_ painting: Painting, to title: String) {
        let trimmed: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        painting.title = String(trimmed.prefix(60))
        try? save()
    }

    func startOver(_ painting: Painting, art: CanvasArt) async {
        painting.store(PaintProgress(canvas: art.canvas))
        await refreshThumbnail(of: painting, art: art, painted: [Bool](repeating: false, count: art.canvas.regionCount))
    }

    func delete(_ painting: Painting) {
        context.delete(painting)
        try? save()
    }

    /// Own photos on the wall. Pictures of ours never count.
    func photoCount() -> Int {
        let photo: String = PaintingOrigin.photo.rawValue
        let descriptor = FetchDescriptor<Painting>(predicate: #Predicate<Painting> { $0.originRaw == photo })
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    func refreshThumbnail(of painting: Painting, art: CanvasArt, painted: [Bool]) async {
        let brush: BrushStyle = painting.brush
        let data: Data? = await Task.detached(priority: .utility) { Self.thumbnail(art, painted: painted, brush: brush) }.value
        // The painting may have been deleted while its picture was drawn.
        guard !painting.isDeleted, painting.modelContext != nil else { return }
        painting.thumbnailData = data
        try? save()
    }

    /// Undoes everything in memory when the disk refuses, so the screen never shows something that was not saved.
    func save() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    nonisolated static func thumbnail(_ art: CanvasArt, painted: [Bool], brush: BrushStyle) -> Data? {
        var look = SurfacePainter.Look()
        look.showsNumbers = false
        look.brush = brush
        guard let image = SurfaceRenderer.picture(art, painted: painted, look: look, longSide: thumbnailSide) else { return nil }
        return PhotoLoader.jpeg(image, quality: 0.8)
    }
}
