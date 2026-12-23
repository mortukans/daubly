import Foundation

/// Stage 4a: the borders between regions as a graph. Between two junctions runs one arc, and both neighbours use that same arc,
/// one forwards and one backwards. That is why painted regions can never leave a gap or overlap.
struct BorderGraph: Equatable {
    /// Arc `a` owns the lattice points `latticeStart[a]..<latticeStart[a + 1]`, stored as x, y pairs.
    var latticeStart: [Int32] = []
    var lattice: [Int32] = []
    /// A closed arc has no junction, for example around an island.
    var arcIsClosed: [Bool] = []
    /// The arc lies on the edge of the picture.
    var arcIsBorder: [Bool] = []
    /// Ring `i` belongs to region `ringRegion[i]` and uses `ringArcs[ringStart[i]..<ringStart[i + 1]]`, each arc * 2 + reversed.
    var ringRegion: [Int32] = []
    var ringStart: [Int32] = []
    var ringArcs: [Int32] = []

    var arcCount: Int { arcIsClosed.count }
}

/// Walks along pixel edges with the region on the right-hand side (y points down).
struct ContourTracer {
    private let region: UnsafePointer<Int32>
    private let w: Int
    private let h: Int
    private static let dx = [1, 0, -1, 0]
    private static let dy = [0, 1, 0, -1]

    private init(region: UnsafePointer<Int32>, w: Int, h: Int) {
        self.region = region
        self.w = w
        self.h = h
    }

    static func trace(_ region: UnsafePointer<Int32>, width: Int, height: Int) -> BorderGraph {
        ContourTracer(region: region, w: width, h: height).run()
    }

    private func at(_ x: Int, _ y: Int) -> Int32 {
        x < 0 || y < 0 || x >= w || y >= h ? -1 : region[y * w + x]
    }

    /// The region on the right-hand side of the edge that leaves the lattice point in direction `d` (0 east, 1 south, 2 west, 3 north).
    private func inner(_ x: Int, _ y: Int, _ d: Int) -> Int32 {
        switch d {
        case 0: return at(x, y)
        case 1: return at(x - 1, y)
        case 2: return at(x - 1, y - 1)
        default: return at(x, y - 1)
        }
    }

    /// The region on the left-hand side.
    private func outer(_ x: Int, _ y: Int, _ d: Int) -> Int32 {
        switch d {
        case 0: return at(x, y - 1)
        case 1: return at(x, y)
        case 2: return at(x - 1, y)
        default: return at(x - 1, y - 1)
        }
    }

    /// Three or more borders meet here.
    private func isJunction(_ vertex: Int32) -> Bool {
        let x = Int(vertex) % (w + 1), y = Int(vertex) / (w + 1)
        let a = at(x - 1, y - 1), b = at(x, y - 1), c = at(x, y), d = at(x - 1, y)
        var changes = 0
        if a != b { changes += 1 }
        if b != c { changes += 1 }
        if c != d { changes += 1 }
        if d != a { changes += 1 }
        return changes > 2
    }

    /// One number per pixel edge, whichever way it is walked.
    private func edgeID(_ vertex: Int32, _ d: UInt8) -> Int {
        var x = Int(vertex) % (w + 1), y = Int(vertex) / (w + 1)
        if d == 2 { x -= 1 }
        if d == 3 { y -= 1 }
        return 2 * (y * (w + 1) + x) + Int(d & 1)
    }

    private func run() -> BorderGraph {
        let vertices = (w + 1) * (h + 1)
        var graph = BorderGraph()
        let seen = Plane<Bool>(count: vertices, repeating: false)
        let arcOf = Plane<Int32>(count: vertices * 2, repeating: 0)
        defer { withExtendedLifetime((seen, arcOf)) {} }
        var points = [Int32](), directions = [UInt8]()
        for sy in 0...h {
            for sx in 0..<w {
                let r = inner(sx, sy, 0)
                if r < 0 || outer(sx, sy, 0) == r || seen.p[sy * (w + 1) + sx] { continue }
                walk(from: sx, sy, region: r, seen: seen.p, points: &points, directions: &directions)
                split(points, directions, region: r, arcOf: arcOf.p, into: &graph)
            }
        }
        graph.latticeStart.append(Int32(graph.lattice.count / 2))
        graph.ringStart.append(Int32(graph.ringArcs.count))
        return graph
    }

    /// Follows one ring back to its start. `seen` marks edges that go east; every ring has at least one.
    private func walk(from sx: Int, _ sy: Int, region r: Int32, seen: UnsafeMutablePointer<Bool>, points: inout [Int32], directions: inout [UInt8]) {
        points.removeAll(keepingCapacity: true)
        directions.removeAll(keepingCapacity: true)
        var x = sx, y = sy, d = 0
        repeat {
            let vertex = y * (w + 1) + x
            if d == 0 { seen[vertex] = true }
            points.append(Int32(vertex))
            directions.append(UInt8(d))
            x += Self.dx[d]
            y += Self.dy[d]
            // Right turn first: that keeps pixels which only touch at a corner apart.
            for turn in 0..<3 {
                let next = turn == 0 ? (d + 1) & 3 : (turn == 1 ? d : (d + 3) & 3)
                if inner(x, y, next) == r && outer(x, y, next) != r {
                    d = next
                    break
                }
            }
        } while !(x == sx && y == sy && d == 0)
    }

    /// Cuts a ring at its junctions and shares arcs that the neighbour has already created.
    private func split(_ points: [Int32], _ directions: [UInt8], region r: Int32, arcOf: UnsafeMutablePointer<Int32>, into graph: inout BorderGraph) {
        let length = points.count
        graph.ringRegion.append(r)
        graph.ringStart.append(Int32(graph.ringArcs.count))
        let first = points.firstIndex(where: { isJunction($0) })
        let closed = first == nil
        let offset = first ?? 0
        var i = 0
        while i < length {
            let a = (offset + i) % length
            var m = 1
            if closed {
                m = length
            } else {
                while !isJunction(points[(a + m) % length]) { m += 1 }
            }
            let known = arcOf[edgeID(points[a], directions[a])]
            if known > 0 {
                graph.ringArcs.append((known - 1) * 2 + 1)
            } else {
                let arc = Int32(graph.arcCount)
                let x = Int(points[a]) % (w + 1), y = Int(points[a]) / (w + 1)
                graph.latticeStart.append(Int32(graph.lattice.count / 2))
                graph.arcIsClosed.append(closed)
                graph.arcIsBorder.append(outer(x, y, Int(directions[a])) < 0)
                for t in 0...m {
                    let q = (a + t) % length
                    if t < m { arcOf[edgeID(points[q], directions[q])] = arc + 1 }
                    graph.lattice.append(points[q] % Int32(w + 1))
                    graph.lattice.append(points[q] / Int32(w + 1))
                }
                graph.ringArcs.append(arc * 2)
            }
            i += m
        }
    }
}
