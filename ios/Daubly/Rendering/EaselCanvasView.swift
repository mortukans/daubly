import DaublyCore
import UIKit

/// The canvas on the easel: a scroll view for two fingers, our own recogniser for one finger,
/// and a stack of layers in picture coordinates.
final class EaselCanvasView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    static let maximumZoom: CGFloat = 12

    /// The model decides what a touch means. All points are picture pixels.
    var onTouch: ((EaselTouchRecognizer.Event) -> Void)?
    var onZoom: ((CGFloat) -> Void)?
    /// Runs when a region has finished flowing in.
    var onSettled: ((Int) -> Void)?

    /// Off in the onboarding, where the whole picture is always visible.
    var allowsZoom = true {
        didSet {
            scrollView.pinchGestureRecognizer?.isEnabled = allowsZoom
            scrollView.isScrollEnabled = allowsZoom
        }
    }

    let art: CanvasArt
    private let renderer: SurfaceRenderer
    private let scrollView = UIScrollView()
    private let content = UIView()
    private let softLayer = CALayer()
    private let sharpLayer = CALayer()
    private let pulse = PulseLayer()
    private let flows = CALayer()
    private let hint = CAShapeLayer()
    /// The photo the canvas was made from, over everything while the painter holds the eye button.
    private let photo = CALayer()
    private let brush = BrushCursor()
    private let touch = EaselTouchRecognizer(target: nil, action: nil)

    private var sharpRect: CGRect = .zero
    private var sharpZoom: CGFloat = 0
    private var hasFitted = false
    private var isRendering = false
    private var needsRender = false
    /// The look has changed since the last drawing was asked for.
    private var isLookOutdated = false
    private var lastBounds: CGSize = .zero
    /// Regions of the chosen colour that are still open, and the part of the picture in which they glow.
    private var pulsing: [Int] = []
    private var pulseRect: CGRect = .null
    /// In picture pixels, while the whole picture is visible.
    private static let shadow = (radius: CGFloat(22), offset: CGFloat(16))
    /// Regions with paint that is still flowing. Undo takes a region out again, and its paint never reaches the bitmaps.
    private var flowing: [Int: FlowLayer] = [:]
    private var wet: Set<Int> = []
    /// Free room around the canvas for the title bar and the paint box.
    var padding: UIEdgeInsets = .zero {
        didSet {
            guard padding != oldValue else { return }
            lastBounds = .zero
            setNeedsLayout()
        }
    }

    init(art: CanvasArt, painted: [Bool], look: SurfacePainter.Look) {
        self.art = art
        renderer = SurfaceRenderer(art: art, painted: painted, look: look)
        super.init(frame: .zero)
        build()
        renderer.renderSoft { [weak self] in self?.show(soft: $0) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: Layers

    private func build() {
        backgroundColor = .clear
        clipsToBounds = true
        scrollView.delegate = self
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .fast
        scrollView.panGestureRecognizer.minimumNumberOfTouches = 2
        scrollView.delaysContentTouches = false
        scrollView.bouncesZoom = true
        addSubview(scrollView)

        content.frame = CGRect(origin: .zero, size: art.size)
        content.layer.backgroundColor = SurfacePainter.paper
        content.layer.shadowColor = UIColor(red: 0.08, green: 0.12, blue: 0.3, alpha: 1).cgColor
        content.layer.shadowOpacity = 0.22
        content.layer.shadowRadius = Self.shadow.radius
        content.layer.shadowOffset = CGSize(width: 0, height: Self.shadow.offset)
        content.layer.shadowPath = CGPath(rect: content.bounds, transform: nil)
        scrollView.addSubview(content)

        softLayer.frame = content.bounds
        softLayer.magnificationFilter = .linear
        sharpLayer.contentsGravity = .resize
        flows.frame = content.bounds
        hint.fillColor = nil
        hint.strokeColor = UIColor(red: 0.14, green: 0.27, blue: 0.85, alpha: 1).cgColor
        hint.isHidden = true
        photo.frame = content.bounds
        photo.contentsGravity = .resize
        photo.opacity = 0
        for layer in [softLayer, sharpLayer, pulse, flows, hint, photo] as [CALayer] { content.layer.addSublayer(layer) }

        addSubview(brush)
        touch.delegate = self
        touch.onEvent = { [weak self] event in self?.forward(event) }
        scrollView.addGestureRecognizer(touch)
    }

    /// Our recogniser reports positions in the scroll view, whose coordinates move with the content.
    private func forward(_ event: EaselTouchRecognizer.Event) {
        func map(_ point: CGPoint) -> CGPoint { content.convert(point, from: scrollView) }
        moveBrush(event)
        switch event {
        case .tap(let p): onTouch?(.tap(map(p)))
        case .strokeBegan(let a, let b): onTouch?(.strokeBegan(from: map(a), to: map(b)))
        case .strokeMoved(let a, let b): onTouch?(.strokeMoved(from: map(a), to: map(b)))
        case .strokeEnded: onTouch?(.strokeEnded)
        case .strokeCancelled: onTouch?(.strokeCancelled)
        case .longPress(let p): onTouch?(.longPress(map(p)))
        }
    }

    /// The loaded brush follows the finger. It never takes touches.
    private func moveBrush(_ event: EaselTouchRecognizer.Event) {
        switch event {
        case .tap(let p): brush.dab(at: convert(p, from: scrollView))
        case .strokeBegan(_, let p), .strokeMoved(_, let p): brush.follow(convert(p, from: scrollView))
        case .strokeEnded, .strokeCancelled: brush.leave()
        case .longPress: break
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        other === scrollView.pinchGestureRecognizer || other === scrollView.panGestureRecognizer
    }

    // MARK: Zoom and position

    /// Points per picture pixel.
    var zoom: CGFloat { max(0.01, scrollView.zoomScale) }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        if lastBounds != bounds.size {
            // Stay fitted when the paint box or the title bar changes size.
            let wasFitted: Bool = !hasFitted || zoom < scrollView.minimumZoomScale * 1.02
            lastBounds = bounds.size
            hasFitted = true
            let fit: CGFloat = fitScale
            scrollView.minimumZoomScale = fit
            // The pinch recogniser only exists while there is room to zoom, so `allowsZoom` has to count here too.
            scrollView.maximumZoomScale = allowsZoom ? fit * Self.maximumZoom : fit
            if wasFitted { scrollView.zoomScale = fit }
            centre()
            if wasFitted { scrollView.contentOffset = CGPoint(x: -scrollView.contentInset.left, y: -scrollView.contentInset.top) }
        }
        updateShadow()
        updatePulse()
        requestSharp()
    }

    /// The shadow keeps the size it has on the screen. Growing with the zoom it would be blurred over more than 250 pixels
    /// at 12x, in every single frame, although hardly any of it is visible.
    private func updateShadow() {
        let share: CGFloat = min(1, scrollView.minimumZoomScale / zoom)
        withoutAnimation {
            content.layer.shadowRadius = Self.shadow.radius * share
            content.layer.shadowOffset = CGSize(width: 0, height: Self.shadow.offset * share)
        }
    }

    private var fitScale: CGFloat {
        max(0.05, min(room.width / art.size.width, room.height / art.size.height))
    }

    /// Small pictures sit in the middle of the free room, large ones can be moved out from under the paint box.
    private func centre() {
        let width: CGFloat = art.size.width * zoom, height: CGFloat = art.size.height * zoom
        let extraX: CGFloat = max(0, (room.width - width) / 2), extraY: CGFloat = max(0, (room.height - height) / 2)
        scrollView.contentInset = UIEdgeInsets(
            top: padding.top + extraY, left: padding.left + extraX, bottom: padding.bottom + extraY, right: padding.right + extraX
        )
    }

    func zoomToFit(animated: Bool) {
        move(to: CGPoint(x: art.size.width / 2, y: art.size.height / 2), scale: scrollView.minimumZoomScale, animated: animated)
    }

    /// Brings a region to the middle, close enough to hit it.
    func reveal(_ region: Int, animated: Bool) {
        let box: CGRect = art.regionBoxes[region]
        let radius: CGFloat = CGFloat(art.canvas.spots(of: region).first?.radius ?? 4)
        let largest: CGFloat = min(room.width / max(1, box.width), room.height / max(1, box.height))
        let wanted: CGFloat = min(largest, max(zoom, 20 / max(1, radius)))
        let scale: CGFloat = min(scrollView.maximumZoomScale, max(scrollView.minimumZoomScale, wanted))
        move(to: art.anchor(of: region), scale: scale, animated: animated)
    }

    /// The part of the view that no bar covers.
    private var room: CGSize {
        CGSize(width: max(1, bounds.width - padding.left - padding.right), height: max(1, bounds.height - padding.top - padding.bottom))
    }

    private func move(to centre: CGPoint, scale: CGFloat, animated: Bool) {
        let change: () -> Void = { [self] in
            scrollView.zoomScale = scale
            self.centre()
            let inset: UIEdgeInsets = scrollView.contentInset
            let wantedX: CGFloat = centre.x * scale - padding.left - room.width / 2, wantedY: CGFloat = centre.y * scale - padding.top - room.height / 2
            let lastX: CGFloat = art.size.width * scale - bounds.width + inset.right, lastY: CGFloat = art.size.height * scale - bounds.height + inset.bottom
            scrollView.contentOffset = CGPoint(x: max(-inset.left, min(lastX, wantedX)), y: max(-inset.top, min(lastY, wantedY)))
        }
        guard animated else {
            change()
            requestSharp()
            return
        }
        UIView.animate(withDuration: 0.38, delay: 0, options: [.curveEaseInOut, .allowUserInteraction], animations: change) { [weak self] _ in
            self?.requestSharp()
        }
    }

    /// Middle of what is visible, in picture pixels.
    var visibleCentre: CGPoint {
        let point = CGPoint(
            x: (bounds.width + padding.left - padding.right) / 2, y: (bounds.height + padding.top - padding.bottom) / 2
        )
        return content.convert(point, from: self)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centre()
        updateHintWidth()
        updateShadow()
        updatePulse()
        onZoom?(zoom / max(0.01, scrollView.minimumZoomScale))
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updatePulse()
        // While moving, new parts are drawn as soon as the sharp picture no longer covers the screen.
        if !scrollView.isZooming && !sharpRect.insetBy(dx: -1, dy: -1).contains(visibleRect) { requestSharp() }
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { requestSharp() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { requestSharp() } }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { requestSharp() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { requestSharp() }

    // MARK: Pictures

    private var visibleRect: CGRect {
        content.convert(bounds, from: self).intersection(content.bounds)
    }

    /// Asks for a sharp picture of the visible part plus a margin. At most one drawing runs, the newest wish wins.
    private func requestSharp() {
        guard hasFitted, window != nil else { return }
        let visible: CGRect = visibleRect
        guard !visible.isNull, visible.width > 0 else { return }
        if !isLookOutdated && abs(sharpZoom - zoom) < 0.0005 && sharpRect.insetBy(dx: -1, dy: -1).contains(visible) { return }
        guard !isRendering else {
            needsRender = true
            return
        }
        isRendering = true
        isLookOutdated = false
        let margin: CGFloat = 0.18
        let wanted: CGRect = visible.insetBy(dx: -visible.width * margin, dy: -visible.height * margin)
        let requestedZoom: CGFloat = zoom
        renderer.renderSharp(rect: wanted, pointsPerPixel: requestedZoom, displayScale: traitCollection.displayScale) { [weak self] picture in
            guard let self else { return }
            isRendering = false
            if let picture {
                sharpZoom = requestedZoom
                show(sharp: picture)
                refreshSoft()
            } else {
                // The old picture stays, and the next movement asks again.
                isLookOutdated = true
            }
            if needsRender {
                needsRender = false
                requestSharp()
            }
        }
    }

    private func refreshSoft() { renderer.renderSoft { [weak self] in self?.show(soft: $0) } }

    private func show(soft picture: SurfaceImage) {
        withoutAnimation { softLayer.contents = picture.image }
    }

    private func show(sharp picture: SurfaceImage) {
        withoutAnimation {
            sharpLayer.contents = picture.image
            sharpLayer.frame = picture.rect
        }
        sharpRect = picture.rect
        updatePulse(mayShrink: true)
    }

    func setLook(_ look: SurfacePainter.Look) {
        renderer.setLook(look)
        isLookOutdated = true
        requestSharp()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { setNeedsLayout() }
    }

    // MARK: Painting

    /// Lets paint flow into a region, starting at a point, and keeps it there.
    func paint(_ region: Int, from origin: CGPoint, reduceMotion: Bool) {
        wet.insert(region)
        renderer.cutOut(region, pointsPerPixel: zoom, displayScale: traitCollection.displayScale) { [weak self] picture in
            guard let self, self.wet.contains(region) else { return }
            guard let picture else {
                settle(region, flow: CALayer())
                return
            }
            let flow = FlowLayer(picture: picture, origin: origin, zoom: zoom, reduceMotion: reduceMotion)
            flows.addSublayer(flow)
            flowing[region] = flow
            flow.run { [weak self] in self?.settle(region, flow: flow) }
        }
    }

    /// The paint is dry: draw it into the bitmaps, then drop the animated layer in the same frame.
    private func settle(_ region: Int, flow: CALayer) {
        flowing[region] = nil
        guard wet.remove(region) != nil else {
            flow.removeFromSuperlayer()
            return
        }
        renderer.add([region]) { [weak self] picture in
            guard let self else { return }
            withoutAnimation {
                // An older picture of another part must not replace a newer one.
                if let picture, picture.rect == self.sharpRect { self.sharpLayer.contents = picture.image }
                flow.removeFromSuperlayer()
            }
            onSettled?(region)
        }
    }

    /// Many regions without any animation of their own.
    func paintAtOnce(_ regions: [Int]) {
        renderer.add(regions) { [weak self] picture in
            guard let self, let picture, picture.rect == self.sharpRect else { return }
            withoutAnimation { self.sharpLayer.contents = picture.image }
        }
    }

    func unpaint(_ regions: [Int]) {
        for region in regions {
            wet.remove(region)
            flowing.removeValue(forKey: region)?.removeFromSuperlayer()
        }
        renderer.remove(regions) { [weak self] picture in
            guard let self else { return }
            if let picture, picture.rect == sharpRect { withoutAnimation { self.sharpLayer.contents = picture.image } }
            refreshSoft()
        }
    }

    // MARK: Guides

    func setPulse(regions: [Int], color: CGColor?, pattern: UIImage?, reduceMotion: Bool) {
        brush.color = color
        brush.isStill = reduceMotion
        pulsing = regions
        if pulseRect.isNull { pulseRect = wantedPulseRect }
        pulse.show(path: pulsePath, color: color, pattern: pattern, reduceMotion: reduceMotion)
    }

    /// What is on screen and half a screen around it. Everything as long as nothing has been laid out.
    private var wantedPulseRect: CGRect {
        guard hasFitted, !visibleRect.isNull else { return content.bounds }
        return visibleRect.insetBy(dx: -visibleRect.width / 2, dy: -visibleRect.height / 2)
    }

    /// Regions that glow right now. The others are far away from the screen.
    var glowing: [Int] { pulsing.filter { art.regionBoxes[$0].intersects(pulseRect) } }

    private var pulsePath: CGPath? {
        // Nil only when the colour is done. An empty path keeps the breath going until an open region comes near.
        pulsing.isEmpty ? nil : art.path(of: glowing)
    }

    /// The glow is drawn again in every frame. Zoomed in, a path over the whole canvas would be a hundred times larger than the
    /// screen, so it only holds what is near. Follows the movement in large steps.
    /// - Parameter mayShrink: only at rest, otherwise the glow would disappear at the edges while the canvas is still zooming in.
    private func updatePulse(mayShrink: Bool = false) {
        guard hasFitted, !visibleRect.isNull else { return }
        let isTooSmall: Bool = !pulseRect.insetBy(dx: -1, dy: -1).contains(visibleRect)
        // Four times the screen is what a new one has.
        let isTooLarge: Bool = pulseRect.width * pulseRect.height > 9 * visibleRect.width * visibleRect.height
        guard isTooSmall || (mayShrink && isTooLarge) else { return }
        pulseRect = wantedPulseRect
        pulse.replace(path: pulsePath)
    }

    /// A cobalt ring that closes in on a region.
    func showHint(for region: Int, reduceMotion: Bool) {
        let radius: CGFloat = max(CGFloat(art.canvas.spots(of: region).first?.radius ?? 6), 16 / zoom)
        let centre: CGPoint = art.anchor(of: region)
        withoutAnimation {
            hint.path = CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius), transform: nil)
            hint.position = centre
            hint.isHidden = false
            hint.opacity = 1
        }
        updateHintWidth()
        hint.removeAllAnimations()
        guard !reduceMotion else { return }
        let ring = CABasicAnimation(keyPath: "transform.scale")
        ring.fromValue = 4
        ring.toValue = 1
        ring.duration = 0.7
        ring.timingFunction = CAMediaTimingFunction(name: .easeOut)
        let beat = CABasicAnimation(keyPath: "transform.scale")
        beat.fromValue = 1
        beat.toValue = 1.18
        beat.beginTime = CACurrentMediaTime() + 0.7
        beat.duration = 0.6
        beat.autoreverses = true
        beat.repeatCount = 6
        hint.add(ring, forKey: "ring")
        hint.add(beat, forKey: "beat")
    }

    /// Lays the photo over the canvas, nil takes it away again.
    func showPhoto(_ image: CGImage?) {
        if let image { withoutAnimation { photo.contents = image } }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.15)
        photo.opacity = image == nil ? 0 : 1
        CATransaction.commit()
    }

    func hideHint() { withoutAnimation { hint.isHidden = true } }

    private func updateHintWidth() { withoutAnimation { hint.lineWidth = 3.5 / zoom } }

    private func withoutAnimation(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }
}
