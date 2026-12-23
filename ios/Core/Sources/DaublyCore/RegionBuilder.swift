import Foundation

/// Stage 3: from colours per pixel to regions that a finger can hit.
/// `label` holds the palette index of each pixel, `region` the number of its connected area.
final class RegionBuilder {
    let width: Int
    let height: Int
    let label: Plane<UInt8>
    let region: Plane<Int32>
    private(set) var regionCount = 0

    private let plane: LabPlane
    private let colors: Plane<Float>
    private let colorCount: Int
    private let mask: SubjectMask?
    private let tuning: ConversionTuning
    private var lab: UnsafeMutablePointer<Float> { plane.p }
    private var count: Int { width * height }

    init(_ plane: LabPlane, palette: [Lab], mask: SubjectMask?, tuning: ConversionTuning) {
        self.plane = plane
        self.mask = mask
        self.tuning = tuning
        width = plane.width
        height = plane.height
        label = Plane<UInt8>(count: plane.count, repeating: 0)
        region = Plane<Int32>(count: plane.count, repeating: 0)
        colorCount = palette.count
        colors = Plane<Float>(count: palette.count * 3, repeating: 0)
        for (i, color) in palette.enumerated() {
            colors.p[i * 3] = color.l
            colors.p[i * 3 + 1] = color.a
            colors.p[i * 3 + 2] = color.b
        }
    }

    /// Runs every step. Afterwards each region has at least the minimum area and the minimum radius,
    /// unless the whole picture is a single region.
    func run(checkpoint: (Double) throws -> Void) rethrows {
        assignNearest()
        try checkpoint(0.1)
        for _ in 0..<tuning.assignRounds {
            if calmBorders() == 0 { break }
            try checkpoint(0.2)
        }
        let limits: [Float] = [5, 0.08 * tuning.minimumArea, 0.2 * tuning.minimumArea, 0.4 * tuning.minimumArea]
        for (i, limit) in limits.enumerated() {
            for _ in 0..<3 {
                if mergeRound(area: limit, radius: i == 3 ? 0.35 * tuning.minimumRadius : 0) == 0 { break }
                try checkpoint(0.25 + 0.05 * Double(i))
            }
        }
        rescue()
        try checkpoint(0.5)
        for round in 0..<3 {
            trim(radius: tuning.minimumRadius * (0.55 + 0.1 * Float(round)))
            try checkpoint(0.55 + 0.1 * Double(round))
            _ = mergeRound(area: tuning.minimumArea * 0.6, radius: tuning.minimumRadius * 0.7)
            Self.majority(label, width: width, height: height, radius: round == 0 ? 3 : 2, rounds: 2)
            try checkpoint(0.6 + 0.1 * Double(round))
        }
        for _ in 0..<40 {
            if mergeRound(area: tuning.minimumArea, radius: tuning.minimumRadius) == 0 { break }
            try checkpoint(0.9)
        }
        regionCount = Self.components(label.p, width: width, height: height, to: region.p)
    }

    // MARK: Colours per pixel

    private func assignNearest() {
        for i in 0..<count {
            var best = Float.greatestFiniteMagnitude
            var index = 0
            for f in 0..<colorCount {
                let d = ColorMath.distanceSquared(lab + i * 3, colors.p + f * 3)
                if d < best {
                    best = d
                    index = f
                }
            }
            label.p[i] = UInt8(index)
        }
    }

    /// One round of iterated conditional modes: a pixel follows its neighbours when its own colour allows it.
    private func calmBorders() -> Int {
        let w = width, h = height, labels = label.p, beta = tuning.beta
        let near = Plane<UInt8>(count: 8, repeating: 0), weight = Plane<Float>(count: 8, repeating: 0)
        defer { withExtendedLifetime((near, weight)) {} }
        var changed = 0
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x, own = labels[i]
                var m = 0
                var same = true
                for dy in -1...1 {
                    let yy = y + dy
                    if yy < 0 || yy >= h { continue }
                    for dx in -1...1 {
                        let xx = x + dx
                        if (dx == 0 && dy == 0) || xx < 0 || xx >= w { continue }
                        let other = labels[yy * w + xx]
                        near.p[m] = other
                        weight.p[m] = dx != 0 && dy != 0 ? 0.7 : 1
                        if other != own { same = false }
                        m += 1
                    }
                }
                if same { continue }
                var bestCost = Float.greatestFiniteMagnitude
                var best = own
                for t in -1..<m {
                    let candidate = t < 0 ? own : near.p[t]
                    var cost = ColorMath.distanceSquared(lab + i * 3, colors.p + Int(candidate) * 3)
                    for q in 0..<m where near.p[q] != candidate { cost += beta * weight.p[q] }
                    if cost < bestCost - 1e-9 {
                        bestCost = cost
                        best = candidate
                    }
                }
                if best != own {
                    labels[i] = best
                    changed += 1
                }
            }
        }
        return changed
    }

    // MARK: Connected areas

    /// Numbers connected areas (4 neighbours) in scan order. Own stack, no recursion. Returns how many there are.
    static func components(_ label: UnsafePointer<UInt8>, width w: Int, height h: Int, to region: UnsafeMutablePointer<Int32>) -> Int {
        let n = w * h
        for i in 0..<n { region[i] = -1 }
        let stack = Plane<Int32>(count: n, repeating: 0)
        defer { withExtendedLifetime(stack) {} }
        var count = 0
        for start in 0..<n where region[start] < 0 {
            let color = label[start], id = Int32(count)
            var top = 1
            stack.p[0] = Int32(start)
            region[start] = id
            while top > 0 {
                top -= 1
                let i = Int(stack.p[top]), x = i % w
                if x > 0 && region[i - 1] < 0 && label[i - 1] == color {
                    region[i - 1] = id
                    stack.p[top] = Int32(i - 1)
                    top += 1
                }
                if x < w - 1 && region[i + 1] < 0 && label[i + 1] == color {
                    region[i + 1] = id
                    stack.p[top] = Int32(i + 1)
                    top += 1
                }
                if i >= w && region[i - w] < 0 && label[i - w] == color {
                    region[i - w] = id
                    stack.p[top] = Int32(i - w)
                    top += 1
                }
                if i + w < n && region[i + w] < 0 && label[i + w] == color {
                    region[i + w] = id
                    stack.p[top] = Int32(i + w)
                    top += 1
                }
            }
            count += 1
        }
        return count
    }

    // MARK: Measuring

    private struct Stats {
        var area: [Int]
        var mean: [Lab]
        var subject: [Float]
        var color: [UInt8]
        var radius: [Float]
    }

    private func measure(count regions: Int, distance: UnsafePointer<Float>?) -> Stats {
        var stats = Stats(area: [Int](repeating: 0, count: regions), mean: [], subject: [], color: [UInt8](repeating: 0, count: regions),
                          radius: [Float](repeating: 0, count: regions))
        let sums = Plane<Double>(count: regions * 4, repeating: 0)
        defer { withExtendedLifetime(sums) {} }
        for i in 0..<count {
            let r = Int(region.p[i]), q = sums.p + r * 4, p = lab + i * 3
            stats.area[r] += 1
            stats.color[r] = label.p[i]
            q[0] += Double(p[0])
            q[1] += Double(p[1])
            q[2] += Double(p[2])
            q[3] += mask.map { Double($0.values[i]) } ?? 128
            if let distance, distance[i] > stats.radius[r] { stats.radius[r] = distance[i] }
        }
        for r in 0..<regions {
            let q = sums.p + r * 4, area = Double(stats.area[r])
            stats.mean.append(Lab(l: Float(q[0] / area), a: Float(q[1] / area), b: Float(q[2] / area)))
            stats.subject.append(Float(q[3] / area))
            stats.radius[r] = stats.radius[r].squareRoot() - 0.5
        }
        return stats
    }

    private func paint(_ index: UInt8) -> Lab {
        let p = colors.p + Int(index) * 3
        return Lab(l: p[0], a: p[1], b: p[2])
    }

    /// Neighbours and lengths of the shared borders, compressed rows.
    struct Neighbours {
        var start: [Int]
        var to: [Int]
        var length: [Int]

        init(_ region: UnsafePointer<Int32>, width w: Int, height h: Int, count: Int) {
            var capacity = 0
            for y in 0..<h {
                for x in 0..<w {
                    let i = y * w + x
                    if x < w - 1 && region[i] != region[i + 1] { capacity += 2 }
                    if y < h - 1 && region[i] != region[i + w] { capacity += 2 }
                }
            }
            let keys = Plane<UInt64>(count: capacity, repeating: 0)
            defer { withExtendedLifetime(keys) {} }
            let size = UInt64(count)
            var m = 0
            for y in 0..<h {
                for x in 0..<w {
                    let i = y * w + x, a = UInt64(region[i])
                    if x < w - 1 && region[i] != region[i + 1] {
                        let b = UInt64(region[i + 1])
                        keys.p[m] = a * size + b
                        keys.p[m + 1] = b * size + a
                        m += 2
                    }
                    if y < h - 1 && region[i] != region[i + w] {
                        let b = UInt64(region[i + w])
                        keys.p[m] = a * size + b
                        keys.p[m + 1] = b * size + a
                        m += 2
                    }
                }
            }
            RadixSort.sort(keys.p, count: m)
            start = [Int](repeating: 0, count: count + 1)
            to = []
            length = []
            var i = 0
            while i < m {
                var j = i
                while j < m && keys.p[j] == keys.p[i] { j += 1 }
                to.append(Int(keys.p[i] % size))
                length.append(j - i)
                start[Int(keys.p[i] / size) + 1] += 1
                i = j
            }
            for r in 0..<count { start[r + 1] += start[r] }
        }
    }

    private static func root(_ parent: UnsafeMutablePointer<Int>, _ index: Int) -> Int {
        var i = index
        while parent[i] != i {
            parent[i] = parent[parent[i]]
            i = parent[i]
        }
        return i
    }

    // MARK: Merging

    /// Every region below the limits joins its best neighbour, smallest first. Returns the number of merges.
    private func mergeRound(area areaLimit: Float, radius radiusLimit: Float) -> Int {
        let regions = Self.components(label.p, width: width, height: height, to: region.p)
        if regions < 2 { return 0 }
        var distance: Plane<Float>?
        if radiusLimit > 0 {
            let plane = Plane<Float>(count: count, repeating: 0)
            DistanceTransform.insideRegions(region.p, width: width, height: height, to: plane.p)
            distance = plane
        }
        defer { withExtendedLifetime(distance) {} }
        var stats = measure(count: regions, distance: distance.map { UnsafePointer($0.p) })
        let near = Neighbours(region.p, width: width, height: height, count: regions)
        let order = Plane<UInt64>(count: regions, repeating: 0)
        let parents = Plane<Int>(count: regions, repeating: 0)
        defer { withExtendedLifetime((order, parents)) {} }
        var m = 0
        for r in 0..<regions {
            parents.p[r] = r
            let factor = tuning.sizeFactor(stats.subject[r])
            let small = Float(stats.area[r]) < areaLimit * factor * factor
            let thin = radiusLimit > 0 && stats.radius[r] < radiusLimit * factor
            if small || thin {
                order.p[m] = UInt64(stats.area[r]) << 32 | UInt64(r)
                m += 1
            }
        }
        RadixSort.sort(order.p, count: m)
        var merges = 0
        for t in 0..<m {
            let r = Int(order.p[t] & 0xFFFF_FFFF)
            if Self.root(parents.p, r) != r { continue }
            guard let target = bestNeighbour(of: r, near: near, stats: stats, parents: parents.p) else { continue }
            parents.p[r] = target
            stats.area[target] += stats.area[r]
            merges += 1
        }
        if merges > 0 {
            for i in 0..<count { label.p[i] = stats.color[Self.root(parents.p, Int(region.p[i]))] }
        }
        return merges
    }

    /// Close in colour, long shared border, not smaller itself.
    private func bestNeighbour(of r: Int, near: Neighbours, stats: Stats, parents: UnsafeMutablePointer<Int>) -> Int? {
        let edges = near.start[r]..<near.start[r + 1]
        var border = 0
        for e in edges { border += near.length[e] }
        var best = Float.greatestFiniteMagnitude
        var target: Int?
        for e in edges {
            let q = Self.root(parents, near.to[e])
            if q == r { continue }
            var shared = 0
            for u in edges where Self.root(parents, near.to[u]) == q { shared += near.length[u] }
            let difference = ColorMath.distanceSquared(stats.mean[r], paint(stats.color[q])).squareRoot()
            var cost = difference + 0.09 * (1 - Float(shared) / Float(border))
            if stats.area[q] < stats.area[r] { cost += 0.05 }
            if cost < best {
                best = cost
                target = q
            }
        }
        return target
    }

    // MARK: Rescue

    /// Small but striking shapes, such as pupils, nostrils or a mouth, grow to a paintable size instead of vanishing.
    private func rescue() {
        let n = count, w = width, h = height
        let regions = Self.components(label.p, width: w, height: h, to: region.p)
        let distance = Plane<Float>(count: n, repeating: 0)
        defer { withExtendedLifetime(distance) {} }
        DistanceTransform.insideRegions(region.p, width: w, height: h, to: distance.p)
        let stats = measure(count: regions, distance: UnsafePointer(distance.p))
        let near = Neighbours(region.p, width: w, height: h, count: regions)
        let grow = Plane<Int>(count: regions, repeating: 0)
        defer { withExtendedLifetime(grow) {} }
        var most = 0
        for r in 0..<regions {
            grow.p[r] = growth(of: r, stats: stats, near: near)
            most = max(most, grow.p[r])
        }
        if most == 0 { return }
        let source = Plane<Int32>(count: n, repeating: 0)
        defer { withExtendedLifetime(source) {} }
        for step in 1...most {
            for i in 0..<n { source.p[i] = region.p[i] }
            let diagonal = step % 2 == 0
            for y in 0..<h {
                for x in 0..<w {
                    let i = y * w + x
                    if grow.p[Int(source.p[i])] != 0 { continue }
                    if let hit = growingNeighbour(x, y, step: step, diagonal: diagonal, source: source.p, grow: grow.p) { region.p[i] = hit }
                }
            }
        }
        for i in 0..<n { label.p[i] = stats.color[Int(region.p[i])] }
    }

    /// How many pixels a region should grow on every side, 0 for none.
    private func growth(of r: Int, stats: Stats, near: Neighbours) -> Int {
        let factor = tuning.sizeFactor(stats.subject[r])
        let wantedRadius = tuning.minimumRadius * factor, wantedArea = tuning.minimumArea * factor * factor
        if stats.radius[r] >= wantedRadius && Float(stats.area[r]) >= wantedArea { return 0 }
        if stats.radius[r] < wantedRadius * 0.4 || stats.subject[r] < 50 { return 0 }
        var sum = 0.0, length = 0.0
        for e in near.start[r]..<near.start[r + 1] {
            let difference = Double(ColorMath.distanceSquared(stats.mean[r], paint(stats.color[near.to[e]]))).squareRoot()
            sum += Double(near.length[e]) * difference
            length += Double(near.length[e])
        }
        if length == 0 || Float(sum / length) < tuning.rescue { return 0 }
        let byRadius = wantedRadius - stats.radius[r]
        let byArea = (max(0, wantedArea - Float(stats.area[r])) / 3.14159).squareRoot() * 0.5
        return min(6, Int((max(byRadius, byArea) + 0.3).rounded(.up)))
    }

    private func growingNeighbour(_ x: Int, _ y: Int, step: Int, diagonal: Bool,
                                  source: UnsafeMutablePointer<Int32>, grow: UnsafeMutablePointer<Int>) -> Int32? {
        for dy in -1...1 {
            let yy = y + dy
            if yy < 0 || yy >= height { continue }
            for dx in -1...1 {
                let xx = x + dx
                if (dx == 0 && dy == 0) || (dx != 0 && dy != 0 && !diagonal) || xx < 0 || xx >= width { continue }
                let q = source[yy * width + xx]
                if grow[Int(q)] >= step { return q }
            }
        }
        return nil
    }

    // MARK: Trimming

    /// Cuts off tails and necks that are thinner than the brush. Freed pixels go to the closest colour next to them.
    private func trim(radius: Float) {
        let n = count, w = width
        _ = Self.components(label.p, width: w, height: height, to: region.p)
        let distance = Plane<Float>(count: n, repeating: 0), core = Plane<UInt8>(count: n, repeating: 0)
        let open = Plane<UInt8>(count: n, repeating: 0), pick = Plane<UInt8>(count: n, repeating: 0)
        let queueA = Plane<Int32>(count: n, repeating: 0), queueB = Plane<Int32>(count: n, repeating: 0)
        defer { withExtendedLifetime((distance, core, open, pick, queueA, queueB)) {} }
        DistanceTransform.insideRegions(region.p, width: w, height: height, to: distance.p)
        let limit = (radius + 0.5) * (radius + 0.5)
        for i in 0..<n { core.p[i] = distance.p[i] >= limit ? 1 : 0 }
        DistanceTransform.toSet(core.p, width: w, height: height, to: distance.p)
        let reach = (radius + tuning.corner) * (radius + tuning.corner)
        var queue = queueA.p, later = queueB.p
        var m = 0
        for i in 0..<n where distance.p[i] > reach {
            open.p[i] = 1
            queue[m] = Int32(i)
            m += 1
        }
        while m > 0 {
            var waiting = 0, settled = 0
            for t in 0..<m {
                let i = Int(queue[t])
                if let color = closestSettledColor(i, open: open.p) {
                    pick.p[i] = color
                    open.p[i] = 2
                    settled += 1
                } else {
                    later[waiting] = Int32(i)
                    waiting += 1
                }
            }
            for t in 0..<m {
                let i = Int(queue[t])
                if open.p[i] == 2 {
                    open.p[i] = 0
                    label.p[i] = pick.p[i]
                }
            }
            if settled == 0 { break }
            swap(&queue, &later)
            m = waiting
        }
    }

    private func closestSettledColor(_ i: Int, open: UnsafeMutablePointer<UInt8>) -> UInt8? {
        let w = width, x = i % w
        var best = Float.greatestFiniteMagnitude
        var color: UInt8?
        func look(_ j: Int) {
            if open[j] != 0 { return }
            let d = ColorMath.distanceSquared(lab + i * 3, colors.p + Int(label.p[j]) * 3)
            if d < best {
                best = d
                color = label.p[j]
            }
        }
        if x > 0 { look(i - 1) }
        if x < w - 1 { look(i + 1) }
        if i >= w { look(i - w) }
        if i + w < count { look(i + w) }
        return color
    }

    /// Majority vote in a disc. Ragged borders become calm ones.
    static func majority(_ label: Plane<UInt8>, width w: Int, height h: Int, radius: Int, rounds: Int) {
        var ox = [Int](), oy = [Int]()
        for y in -radius...radius {
            for x in -radius...radius where x * x + y * y <= radius * radius + 1 {
                ox.append(x)
                oy.append(y)
            }
        }
        let n = w * h, m = ox.count
        let source = Plane<UInt8>(count: n, repeating: 0), votes = Plane<Int>(count: 256, repeating: 0), seen = Plane<UInt8>(count: m, repeating: 0)
        defer { withExtendedLifetime((source, votes, seen)) {} }
        let src = source.p
        for _ in 0..<rounds {
            for i in 0..<n { src[i] = label.p[i] }
            for y in 0..<h {
                for x in 0..<w {
                    let i = y * w + x, own = src[i]
                    var same = true
                    for q in 0..<m {
                        let xx = x + ox[q], yy = y + oy[q]
                        if xx >= 0 && yy >= 0 && xx < w && yy < h && src[yy * w + xx] != own {
                            same = false
                            break
                        }
                    }
                    if same { continue }
                    var k = 0
                    for q in 0..<m {
                        let xx = x + ox[q], yy = y + oy[q]
                        if xx < 0 || yy < 0 || xx >= w || yy >= h { continue }
                        let color = src[yy * w + xx]
                        if votes.p[Int(color)] == 0 {
                            seen.p[k] = color
                            k += 1
                        }
                        votes.p[Int(color)] += 1
                    }
                    var best = votes.p[Int(own)]
                    var winner = own
                    for z in 0..<k {
                        let color = seen.p[z]
                        if votes.p[Int(color)] > best {
                            best = votes.p[Int(color)]
                            winner = color
                        }
                    }
                    for z in 0..<k { votes.p[Int(seen.p[z])] = 0 }
                    label.p[i] = winner
                }
            }
        }
    }
}
