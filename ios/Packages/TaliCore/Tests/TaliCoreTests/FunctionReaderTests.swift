import Foundation
import Testing

@testable import TaliCore

/// Photos of functions read from start to end, the same ones as Android's `FunctionReaderTest`.
@Suite struct FunctionReaderTests {
  @Test func readsPhotosOfFunctions() throws {
    var repo = URL(fileURLWithPath: #filePath)
    for _ in 0..<6 { repo.deleteLastPathComponent() }
    let net = try #require(FunctionNet(Data(contentsOf: repo.appendingPathComponent("app/src/main/assets/function-reader.bin"))))
    let reader = FunctionReader(net)
    let bytes = [UInt8](try Data(contentsOf: repo.appendingPathComponent("testdata/functions.cases")))
    var at = 0
    func word() -> Int {
      defer { at += 4 }
      return Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24
    }
    let n = word()
    #expect(n > 10)
    let start = Date()
    for _ in 0..<n {
      let w = word(), h = word(), t = word()
      let says = String(decoding: bytes[at..<(at + t)], as: UTF8.self)
      at += t
      let picture = Grey(bytes[at..<(at + w * h)].map { Float($0) }, w, h)
      at += w * h
      #expect(reader.read(picture) == says)
    }
    print("reading a function: \(Int(Date().timeIntervalSince(start) * 1000) / n) ms each")
  }
}
