// Regression tests for SVG smooth curve control-point rules in path_flatten.
// The reflected first control point is only used when the previous command was
// the matching curve type; otherwise it coincides with the current point.
using std::Result;
using std::Unit;
using std::vector;

public namespace path_smooth_tests {
func fail(name : *char) : bool { unsafe { printf("path-smooth FAIL %s\n", name) }; return false }

public func run() : bool {
    // A smooth cubic after a line must not reflect a stale control point: its
    // first control point is the current point, so the curve cannot bulge
    // past the y=10 endpoint line.
    var c = vector<PathCommand>()
    c.push(PathCommand.MoveTo(Point.new(0.0f, 0.0f)))
    c.push(PathCommand.LineTo(Point.new(0.0f, 10.0f)))
    c.push(PathCommand.SmoothCubicTo(Point.new(10.0f, 10.0f), Point.new(10.0f, 0.0f)))
    var p = Path { commands : c, fill_rule : 0u8 }
    var f = path_flatten(&p)
    if(!f.valid || f.points.size() < 4u) { return fail("cubic-valid") }
    if(f.bounds.y < 0.0f || f.bounds.y + f.bounds.h > 10.01f) { return fail("cubic-no-stale-reflection") }

    // Same rule for quadratic smoothing after a line.
    var q = vector<PathCommand>()
    q.push(PathCommand.MoveTo(Point.new(0.0f, 0.0f)))
    q.push(PathCommand.LineTo(Point.new(0.0f, 10.0f)))
    q.push(PathCommand.SmoothQuadTo(Point.new(10.0f, 0.0f)))
    var pq = Path { commands : q, fill_rule : 0u8 }
    var fq = path_flatten(&pq)
    if(!fq.valid || fq.points.size() < 4u) { return fail("quad-valid") }
    if(fq.bounds.y < 0.0f || fq.bounds.y + fq.bounds.h > 10.01f) { return fail("quad-no-stale-reflection") }

    // A smooth cubic immediately following a cubic still reflects the
    // previous second control point (2*p - c2), producing an upward bulge.
    var c2 = vector<PathCommand>()
    c2.push(PathCommand.MoveTo(Point.new(0.0f, 10.0f)))
    c2.push(PathCommand.CubicTo(Point.new(0.0f, 0.0f), Point.new(10.0f, 20.0f), Point.new(10.0f, 10.0f)))
    c2.push(PathCommand.SmoothCubicTo(Point.new(20.0f, 0.0f), Point.new(20.0f, 10.0f)))
    var pc2 = Path { commands : c2, fill_rule : 0u8 }
    var fc2 = path_flatten(&pc2)
    if(!fc2.valid || fc2.bounds.y > 5.0f) { return fail("cubic-reflect-after-cubic") }
    return true
}
}
