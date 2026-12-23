import DaublyCore
import SwiftUI

/// Puts the UIKit canvas into SwiftUI. The model talks to the view directly, so SwiftUI updates stay cheap.
struct EaselCanvas: UIViewRepresentable {
    let model: EaselModel
    let padding: EdgeInsets

    func makeUIView(context: Context) -> EaselCanvasView {
        let view = EaselCanvasView(art: model.art, painted: model.progress.isPainted, look: model.look)
        view.padding = UIEdgeInsets(top: padding.top, left: padding.leading, bottom: padding.bottom, right: padding.trailing)
        model.attach(view)
        return view
    }

    func updateUIView(_ view: EaselCanvasView, context: Context) {
        view.padding = UIEdgeInsets(top: padding.top, left: padding.leading, bottom: padding.bottom, right: padding.trailing)
    }
}
