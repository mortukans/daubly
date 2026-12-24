import DaublyCore
import SwiftUI

/// Canvas on paper: size, sheets, paints, and the PDF.
struct PrintKitView: View {
    let painting: Painting
    let art: CanvasArt

    @Environment(Router.self) private var router
    @Environment(Store.self) private var store
    @Environment(UserSettings.self) private var settings
    @State private var sheets = 1
    @State private var outline: UIImage?
    @State private var mixtures: [String] = []
    @State private var isMaking = false
    @State private var failed = false
    @State private var showsLimit = false
    @State private var shared: SharedFile?

    private var plan: PrintPlan {
        PrintPlan(pictureWidth: art.canvas.width, pictureHeight: art.canvas.height, paper: settings.paper, sheets: sheets)
    }

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(title: String(localized: "Print kit"), back: { router.back() })
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    sheetPreview
                    options
                    colors
                }
                .padding(.horizontal, Theme.margin)
                .padding(.vertical, 12)
            }
            bottom
        }
        .studioWall()
        .task { await prepare() }
        .sheet(isPresented: $showsLimit) { LimitSheet(kind: .print, onUnlocked: make) }
        .sheet(item: $shared) { file in ShareSheet(items: file.items).presentationDetents([.medium, .large]) }
        .alert("The PDF could not be made", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("There may be no free space left on this iPhone.")
        }
    }

    private var sheetPreview: some View {
        VStack(spacing: 12) {
            SheetLayout(plan: plan, outline: outline).frame(height: 250).frame(maxWidth: .infinity)
            Text(verbatim: Formats.size(widthInCentimetres: plan.widthInCentimetres, heightInCentimetres: plan.heightInCentimetres))
                .displayFont(19, .bold, relativeTo: .title3)
                .foregroundStyle(Theme.ink)
            Text(plan.tiles.count == 1 ? "One sheet, no gluing" : "\(plan.tiles.count) sheets that overlap by a centimeter")
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            ChoiceRow(title: "Paper", options: PaperSize.allCases.map { ($0, $0.name) }, selection: paperBinding)
            ChoiceRow(title: "Size", options: [(1, String(localized: "Small")), (2, String(localized: "Medium")), (3, String(localized: "Large")), (4, String(localized: "Poster"))], selection: $sheets)
            Text("Fine pictures are easier to paint on several sheets.").font(.footnote).foregroundStyle(Theme.inkSoft)
        }
        .padding(16)
        .card()
    }

    private var paperBinding: Binding<PaperSize> {
        Binding(get: { settings.paper }, set: { settings.paper = $0 })
    }

    private var colors: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Your paints").headingFont().foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text("Amounts for two thin coats and mixtures of ordinary acrylics. Both are a guide: test on paper first.")
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
                .padding(.bottom, 8)
            VStack(spacing: 0) {
                let amounts: [Double] = plan.millilitres(canvas: art.canvas)
                ForEach(art.canvas.palette.indices, id: \.self) { index in
                    ColorRow(
                        number: index + 1, color: art.canvas.palette[index], name: PaintText.name(art.names[index]),
                        mixture: mixtures.indices.contains(index) ? mixtures[index] : "", amount: Formats.millilitres(amounts[index])
                    )
                }
            }
            .card()
        }
    }

    private var bottom: some View {
        VStack(spacing: 8) {
            Button(action: make) {
                if isMaking { ProgressView().tint(Theme.onCobalt) } else { ButtonLabel(title: "Make the PDF", icon: "print") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isMaking || mixtures.isEmpty)
            .accessibilityIdentifier("makePDF")
            Text("Print it at 100 percent, or send it to a print shop.").font(.footnote).foregroundStyle(Theme.inkSoft)
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
    }

    // MARK: Work

    private func prepare() async {
        guard mixtures.isEmpty else { return }
        let art: CanvasArt = self.art
        let palette: [RGBColor] = art.canvas.palette
        async let picture: CGImage? = Task.detached(priority: .userInitiated) { () -> CGImage? in
            var look = SurfacePainter.Look()
            look.showsTexture = false
            return SurfaceRenderer.picture(art, painted: [Bool](repeating: false, count: art.canvas.regionCount), look: look, longSide: 1000, pointsPerPixel: 0.6)
        }.value
        let found: [PaintMixture] = await Task.detached(priority: .userInitiated) { () -> [PaintMixture] in
            let mixer = PaintMixer()
            return palette.map { mixer.mixture(for: $0) }
        }.value
        mixtures = found.map { PaintText.mixture($0) }
        outline = await picture.map { UIImage(cgImage: $0) }
    }

    private func make() {
        guard !isMaking else { return }
        guard PlanLimits(isPro: store.isPro).canPrint(credits: settings.printCredits) else {
            showsLimit = true
            return
        }
        isMaking = true
        let kit = PrintKitPDF(art: art, plan: plan, texts: texts(), brush: painting.brush)
        Task {
            let url: URL? = await Task.detached(priority: .userInitiated) { () -> URL? in try? kit.write() }.value
            isMaking = false
            guard let file = url else {
                failed = true
                return
            }
            // A credit is spent only when there is a file.
            if !store.isPro { settings.printCredits = max(0, settings.printCredits - 1) }
            shared = SharedFile(items: [file])
        }
    }

    private func texts() -> PrintKitPDF.Texts {
        let plan: PrintPlan = self.plan
        let count: Int = plan.tiles.count
        let size: String = Formats.size(widthInCentimetres: plan.widthInCentimetres, heightInCentimetres: plan.heightInCentimetres)
        return PrintKitPDF.Texts(
            title: painting.title,
            size: String(localized: "Finished size \(size)") + " · " + PaintText.colors(art.canvas.palette.count) + " · " + PaintText.areas(art.canvas.regionCount),
            colorsHeading: String(localized: "Your paints"),
            amountNote: String(localized: "Amounts for two thin coats and mixtures of ordinary acrylics. Both are a guide: test on paper first."),
            steps: steps(sheets: count),
            stepsHeading: String(localized: "How to do it"),
            names: art.names.map { PaintText.name($0) },
            mixtures: mixtures,
            amounts: plan.millilitres(canvas: art.canvas).map { Formats.millilitres($0) },
            sheets: plan.tiles.enumerated().map { index, tile in
                String(localized: "Sheet \(index + 1) of \(count), row \(tile.row + 1), column \(tile.column + 1)")
            },
            ruler: String(localized: "This line is 5 cm long"),
            footer: String(localized: "Made with Daubly")
        )
    }

    private func steps(sheets: Int) -> [String] {
        var list: [String] = [String(localized: "Print the numbered sheets at 100 percent. The short line at the bottom must measure 5 cm.")]
        if sheets > 1 { list.append(String(localized: "Cut along the dashed lines and glue the sheets over one another.")) }
        list.append(String(localized: "Use heavy paper from 160 g, or glue the print onto a stretched canvas."))
        list.append(String(localized: "Start with the light numbers and large areas. Let each color dry before you paint next to it."))
        return list
    }
}

/// The sheets glued together, with the numbered canvas across them and red lines where one sheet ends.
private struct SheetLayout: View {
    let plan: PrintPlan
    let outline: UIImage?

    var body: some View {
        GeometryReader { proxy in
            let columns = CGFloat(plan.columns), rows = CGFloat(plan.rows)
            let page = CGSize(width: plan.pageWidth, height: plan.pageHeight)
            // Neighbouring sheets share the glued strip and lose their inner margins.
            let lost: CGFloat = 2 * PrintPlan.margin + PrintPlan.overlap
            let paper = CGSize(width: columns * page.width - (columns - 1) * lost, height: rows * page.height - (rows - 1) * lost)
            let scale: CGFloat = min(proxy.size.width / paper.width, proxy.size.height / paper.height)
            let size = CGSize(width: paper.width * scale, height: paper.height * scale)
            ZStack {
                Rectangle().fill(Color.white).shadow(color: Color.black.opacity(0.2), radius: 7, x: 0, y: 5)
                if let outline { Image(uiImage: outline).resizable().frame(width: pictureSize.width * scale, height: pictureSize.height * scale) }
                CutLines(columns: plan.columns, rows: plan.rows).stroke(Theme.vermilion, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            }
            .frame(width: size.width, height: size.height)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }

    /// In points on paper.
    private var pictureSize: CGSize {
        CGSize(width: plan.widthInCentimetres * 72 / 2.54, height: plan.heightInCentimetres * 72 / 2.54)
    }
}

private struct CutLines: Shape {
    let columns: Int
    let rows: Int

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for column in stride(from: 1, to: columns, by: 1) {
            let x: CGFloat = rect.minX + rect.width * CGFloat(column) / CGFloat(columns)
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        for row in stride(from: 1, to: rows, by: 1) {
            let y: CGFloat = rect.minY + rect.height * CGFloat(row) / CGFloat(rows)
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return path
    }
}

/// Title and two to four equal choices.
struct ChoiceRow<Value: Hashable>: View {
    let title: LocalizedStringKey
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7).frame(width: 62, alignment: .leading)
            HStack(spacing: 7) {
                ForEach(options, id: \.0) { option in choice(option.0, option.1) }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func choice(_ value: Value, _ name: String) -> some View {
        let isOn: Bool = value == selection
        return Button { selection = value } label: {
            Text(verbatim: name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .foregroundStyle(isOn ? Theme.onCobalt : Theme.ink)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isOn ? Theme.cobalt : Theme.wall, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct ColorRow: View {
    let number: Int
    let color: RGBColor
    let name: String
    let mixture: String
    let amount: String

    var body: some View {
        HStack(spacing: 12) {
            swatch
            Text(verbatim: String(number)).displayFont(14, .bold, relativeTo: .callout).foregroundStyle(Theme.ink).frame(width: 26, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                // Three paints do not fit on one line next to the amount: wrap, never cut.
                Text(verbatim: mixture).font(.caption).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(verbatim: amount).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.ink).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 0.5).padding(.leading, 66) }
        .accessibilityElement(children: .combine)
    }

    /// A blob of real paint.
    private var swatch: some View {
        ZStack {
            Color(cgColor: color.cgColor)
            Image("stroke_b_shade").opacity(0.62)
            Image("stroke_b_light").opacity(0.46)
        }
        .frame(width: 34, height: 34)
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

extension PaperSize {
    var name: String {
        switch self {
        case .a4: return "A4"
        case .a3: return "A3"
        case .letter: return String(localized: "Letter")
        }
    }
}
