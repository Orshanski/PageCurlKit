import XCTest
@testable import PageCurlKit

final class ShaderUniformsLayoutTests: XCTestCase {

    func testSwiftFieldsMatchShaderStruct() throws {
        XCTAssertEqual(swiftFields(of: CurlUniforms()), try shaderFields(of: "CurlUniforms"))
        XCTAssertEqual(swiftFields(of: StageUniforms()), try shaderFields(of: "LeafStage"))
    }

    private func swiftFields(of uniforms: Any) -> [String] {
        Mirror(reflecting: uniforms).children.compactMap(\.label)
    }

    private func shaderFields(of name: String) throws -> [String] {
        let source = pageCurlShaderSource
        let start = try XCTUnwrap(source.range(of: "struct \(name) {"))
        let end = try XCTUnwrap(source.range(of: "};", range: start.upperBound..<source.endIndex))
        return source[start.upperBound..<end.lowerBound]
            .split(separator: "\n")
            .compactMap { line -> String? in
                let code = line.split(separator: "/").first ?? ""
                let words = code.split(whereSeparator: { $0 == " " || $0 == ";" })
                guard words.count == 2, ["float", "LeafStage"].contains(words[0]) else { return nil }
                return String(words[1])
            }
    }

    func testLayoutIsTightFloats() {
        XCTAssertEqual(MemoryLayout<CurlUniforms>.size, 30 * MemoryLayout<Float>.size)
        XCTAssertEqual(MemoryLayout<CurlUniforms>.stride, MemoryLayout<CurlUniforms>.size)
    }
}
