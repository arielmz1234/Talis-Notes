import Testing

@testable import TaliCore

struct LineJointTests {
  private func line(_ a: Pt, _ b: Pt) -> ShapeGeometry { .line(a: a, b: b, arrowStart: false, arrowEnd: false, ticks: false) }

  @Test func twoParallelLinesHaveAJointAtEachEnd() {
    let lines = [line(Pt(100, 100), Pt(100, 300)), line(Pt(140, 100), Pt(140, 300))]
    let j = LineJoint.joints(lines, meet: 5, minLength: 10, centre: Pt(120, 200))
    #expect(j.count == 2)
    #expect(Set([j[0].at, j[1].at]) == Set([Pt(100, 100), Pt(100, 300)]), "both ends of the longest line")
    for joint in j {
      let k = joint.share(at: joint.end(at: 1.5))
      #expect(abs(k - 1.5) < 1e-4)
      let out = zip(lines, joint.fixedA).map { LineJoint.lengthened($0, fixedA: $1, by: k) }
      // The end away from the joint stays, the joint's end grows by half: 300 long, both lines.
      for (g, before) in zip(out, lines) {
        guard let (a, b) = LineJoint.ends(g), let (a0, b0) = LineJoint.ends(before) else { return #expect(Bool(false)) }
        #expect(abs(a.dist(b) - 300) < 0.01)
        let kept = joint.at.y < 200 ? max(a.y, b.y) : min(a.y, b.y)
        #expect(kept == (joint.at.y < 200 ? max(a0.y, b0.y) : min(a0.y, b0.y)), "the far ends stay put")
      }
    }
  }

  @Test func linesMeetingAtAPointKeepItAndHaveOneJoint() {
    let lines = [line(Pt(0, 0), Pt(200, 0)), line(Pt(0, 0), Pt(100, 100))]
    let j = LineJoint.joints(lines, meet: 5, minLength: 10, centre: Pt(100, 50))
    #expect(j.count == 1)
    #expect(j[0].pivot == Pt(0, 0) && j[0].at == Pt(200, 0))
    #expect(j[0].fixedA == [true, true])
  }

  @Test func anythingButLinesHasNone() {
    let lines = [line(Pt(0, 0), Pt(200, 0)), .ellipse(center: Pt(50, 50), rx: 20, ry: 20, rotation: 0)]
    #expect(LineJoint.joints(lines, meet: 5, minLength: 10, centre: Pt(100, 50)).isEmpty)
    #expect(LineJoint.joints([line(Pt(0, 0), Pt(200, 0))], meet: 5, minLength: 10, centre: Pt(100, 0)).isEmpty, "one line has its own dots")
  }

  @Test func aCurveStretchesAlongItsLine() {
    let g = ShapeGeometry.curve(points: [Pt(0, 0), Pt(50, 20), Pt(100, 0)])
    guard let (a, b) = LineJoint.ends(LineJoint.lengthened(g, fixedA: true, by: 2)) else { return #expect(Bool(false)) }
    #expect(a == Pt(0, 0))
    #expect(abs(b.x - 200) < 0.01 && abs(b.y) < 0.01)
  }
}
