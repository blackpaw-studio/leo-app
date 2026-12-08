import Foundation
import Testing

@testable import LeoSyntax

@MainActor
@Suite("LeoTreeSitterDocument")
struct LeoTreeSitterDocumentTests {
    @Test("a Swift keyword and string come back as tokens")
    func swiftHighlights() async throws {
        let source = "let name = \"leo\"\n"
        let document = try #require(LeoTreeSitterDocument(
            language: .swift, fileExtension: "swift", content: { source }, onInvalidate: { _ in }))
        document.didChange(in: NSRange(location: 0, length: 0), delta: source.utf16.count)

        let highlights = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))

        let tokens = highlights.compactMap { highlight in highlight.token.map { (($0), (source as NSString).substring(with: highlight.range)) } }
        #expect(tokens.contains { $0.0 == .keyword && $0.1 == "let" })
        #expect(tokens.contains { $0.0 == .string && $0.1.contains("leo") })
    }

    /// What a painter that lets the later highlight win shows at `offset`.
    private func colour(at offset: Int, in highlights: [LeoTreeSitterDocument.Highlight]) -> LeoSyntaxToken?? {
        highlights.last { NSLocationInRange(offset, $0.range) }.map(\.token)
    }

    @Test("a @spell capture after @comment leaves the comment coloured")
    func spellDoesNotResetAComment() async throws {
        let source = "let x = 1 // note\n"
        let document = try #require(LeoTreeSitterDocument(
            language: .swift, fileExtension: "swift", content: { source }, onInvalidate: { _ in }))
        document.didChange(in: NSRange(location: 0, length: 0), delta: source.utf16.count)

        let highlights = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))

        #expect(colour(at: 11, in: highlights) == .some(.comment))
    }

    /// How many times the document read the whole text to follow one edit
    /// and colour the result.
    private func readsForOneEdit(knowingLength: Bool) async throws -> Int {
        var source = "let x = 1\n"
        var reads = 0
        let known: @MainActor () -> Int = { source.utf16.count }
        let document = try #require(LeoTreeSitterDocument(
            language: .swift, fileExtension: "swift", content: { reads += 1; return source },
            length: knowingLength ? known : nil, onInvalidate: { _ in }))
        document.didChange(in: NSRange(location: 0, length: 0), delta: source.utf16.count)
        _ = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))
        reads = 0

        document.willChange(in: NSRange(location: 3, length: 0))
        source.insert("y", at: source.index(source.startIndex, offsetBy: 3))
        document.didChange(in: NSRange(location: 3, length: 0), delta: 1)
        _ = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))
        return reads
    }

    @Test("a host that knows the length saves the document a copy of the text per edit")
    func aKnownLengthSavesACopy() async throws {
        let without = try await readsForOneEdit(knowingLength: false)
        let with = try await readsForOneEdit(knowingLength: true)
        #expect(with < without)
    }
}

// MARK: - Symbol details (container, signature, name range) per language

extension LeoTreeSitterDocumentTests {
    private func symbols(
        _ language: LeoSyntaxLanguage, _ fileExtension: String, _ source: String
    ) async throws -> [LeoTreeSitterDocument.Symbol] {
        let document = try #require(LeoTreeSitterDocument(
            language: language, fileExtension: fileExtension, content: { source }, onInvalidate: { _ in }))
        return try #require(await document.outline()).symbols
    }

    private func symbol(
        _ symbols: [LeoTreeSitterDocument.Symbol], _ name: String, _ kind: String? = nil
    ) throws -> LeoTreeSitterDocument.Symbol {
        try #require(symbols.first { $0.name == name && (kind == nil || $0.kind == kind) }, "no \(kind ?? "") \(name)")
    }

    @Test("symbols carry a name range, the enclosing type and a one-line signature (Python, JavaScript)")
    func symbolsCarryContainerSignatureAndRange() async throws {
        let python = "class Greeter:\n    def greet(self, name):\n        return name\n\ndef free(): pass\n"
        let py = try await symbols(.python, "py", python)
        let greeter = try symbol(py, "Greeter")
        #expect(greeter.container == nil)
        #expect(greeter.signature == "class Greeter:")
        #expect(greeter.nameRange == (python as NSString).range(of: "Greeter"))
        let greet = try symbol(py, "greet")
        #expect(greet.container == "Greeter")
        #expect(greet.signature == "def greet(self, name):")
        #expect(greet.nameRange == (python as NSString).range(of: "greet"))
        #expect(try symbol(py, "free").container == nil)

        let javaScript = "class Box {\n  open(a) { return a }\n}\nfunction go() {}\n"
        let js = try await symbols(.javascript, "js", javaScript)
        #expect(try symbol(js, "Box").signature == "class Box {")
        let open = try symbol(js, "open")
        #expect(open.container == "Box")
        #expect(open.signature == "open(a) { return a }")
        #expect(open.nameRange == (javaScript as NSString).range(of: "open"))
        #expect(try symbol(js, "go").container == nil)
    }

    @Test("a signature is one trimmed line of at most 120 characters")
    func signatureIsBounded() async throws {
        let long = "func " + String(repeating: "a", count: 200) + "() {}\n"
        let sig = try symbol(try await symbols(.swift, "swift", long), String(repeating: "a", count: 200)).signature
        #expect(sig.count == 120)
        #expect(!sig.contains("\n"))
    }

    @Test("a symbol knows the kind of its container: a def in a class, and a def in a def")
    func symbolsCarryTheContainersKind() async throws {
        let source = "class A:\n    def m(self):\n        def inner(): pass\n\ndef free(): pass\n"
        let py = try await symbols(.python, "py", source)

        #expect(try symbol(py, "A").containerKind == nil)
        #expect(try symbol(py, "m").containerKind == "class")
        #expect(try symbol(py, "inner").containerKind == "function")
        #expect(try symbol(py, "inner").container == "m")
        #expect(try symbol(py, "free").containerKind == nil)
    }

    /// The text of `symbol`'s signature the name's range covers.
    private func named(_ symbol: LeoTreeSitterDocument.Symbol) throws -> String {
        let range = try #require(symbol.nameInSignature, "no name range in \(symbol.signature)")
        return (symbol.signature as NSString).substring(with: range)
    }

    @Test("the name's place in the signature is the declaration's own, not the first match of its text")
    func nameInSignatureIsTheDeclarationsName() async throws {
        let py = try await symbols(.python, "py", "def f():\n    pass\n")
        let f = try symbol(py, "f")
        #expect(f.nameInSignature == NSRange(location: 4, length: 1))
        #expect(try named(f) == "f")

        let go = try await symbols(.go, "go", "package main\nfunc (r *Reader) Read(p []byte) {}\nfunc (r *Read) Read() {}\n")
        let reads = go.filter { $0.name == "Read" }
        #expect(reads.count == 2)
        #expect(try reads.map(named) == ["Read", "Read"])
        #expect(reads.map { $0.nameInSignature?.location } == [17, 15], "after the receiver, not the type Read in it")

        let swift = try await symbols(.swift, "swift", "func c() {}\nlet e = 1\n")
        #expect(try named(symbol(swift, "c")) == "c")
        #expect(try named(symbol(swift, "e")) == "e")
    }

    @Test("a signature that skips attribute lines locates the name on the line it kept")
    func nameInSignatureAfterAttributeLines() async throws {
        let swift = try await symbols(.swift, "swift", "@MainActor\n@discardableResult\nfunc go() {}\n")
        #expect(try named(symbol(swift, "go")) == "go")
    }

    @Test("a name that is not on the signature's line has no range")
    func nameBeyondTheSignatureHasNoRange() async throws {
        let long = "def " + String(repeating: "a", count: 200) + "():\n    pass\n"
        let py = try await symbols(.python, "py", long)
        let found = try #require(py.first { $0.name.hasPrefix("aaa") })
        #expect(found.nameInSignature == nil, "cut at 120 characters, the name no longer fits")
    }

    private static let swiftSource = """
    struct Outer {
        var count = 1
        enum Mode { case fast, slow }
        func method(_ a: Int) -> Int {
            let inner = 2
            return a
        }
        init() {}
        subscript(i: Int) -> Int { i }
    }
    extension Outer: Equatable {}
    protocol Shape { func area() -> Double }
    actor Store {}
    final class Impl: Shape { func area() -> Double { 0 } }
    func free() {}
    """

    @Test("Swift symbols carry struct, enum, extension, protocol and member kinds, containers and signatures")
    func swiftSymbolsCarryKindContainerSignature() async throws {
        let all = try await symbols(.swift, "swift", Self.swiftSource)
        func row(_ name: String, _ kind: String) throws -> (container: String?, signature: String) {
            let found = try symbol(all, name, kind)
            return (found.container, found.signature)
        }
        #expect(try row("Outer", "struct") == (nil, "struct Outer {"))
        #expect(try row("count", "property") == ("Outer", "var count = 1"))
        #expect(try row("Mode", "enum") == ("Outer", "enum Mode { case fast, slow }"))
        #expect(try row("fast", "constant").container == "Mode")
        #expect(try row("slow", "constant").container == "Mode")
        #expect(try row("method", "method") == ("Outer", "func method(_ a: Int) -> Int {"))
        #expect(try row("init", "method") == ("Outer", "init() {}"))
        #expect(try row("subscript", "method").container == "Outer")
        #expect(try row("Outer", "extension") == (nil, "extension Outer: Equatable {}"))
        #expect(try row("Shape", "interface").container == nil)
        #expect(try row("area", "method").container == "Shape")
        #expect(try row("Store", "class").container == nil)
        #expect(all.filter { $0.name == "area" }.map(\.container) == ["Shape", "Impl"])
        #expect(try row("free", "function") == (nil, "func free() {}"))
        #expect(!all.contains { $0.name == "inner" }, "locals stay out of the outline")
        #expect(all.map(\.line) == all.map(\.line).sorted())
    }

    @Test("TypeScript, Go and Zig list their declarations")
    func otherLanguagesHaveSymbols() async throws {
        let ts = try await symbols(.typescript, "ts", """
        interface Shape { area(): number }
        class Box { open(a: number) { return a } }
        enum Mode { A }
        type Id = string
        function go() {}
        """)
        #expect(try symbol(ts, "Shape").kind == "interface")
        #expect(try symbol(ts, "Box").kind == "class")
        #expect(try symbol(ts, "open").container == "Box")
        #expect(try symbol(ts, "Mode").kind == "enum")
        #expect(try symbol(ts, "Id").kind == "type")
        #expect(try symbol(ts, "go").kind == "function")

        let goSymbols = try await symbols(.go, "go", """
        package main
        type Server struct{}
        type Handler interface{ Serve() }
        func (s *Server) Run() {}
        func main() {}
        const Limit = 3
        """)
        #expect(try symbol(goSymbols, "Server").kind == "struct")
        #expect(try symbol(goSymbols, "Handler").kind == "interface")
        #expect(try symbol(goSymbols, "Run").kind == "method")
        #expect(try symbol(goSymbols, "main").kind == "function")
        #expect(try symbol(goSymbols, "Limit").kind == "constant")

        let zig = try await symbols(.zig, "zig", """
        const Point = struct {
            x: i32,
            pub fn norm(self: Point) i32 { return self.x; }
        };
        pub fn main() void {}
        const limit = 3;
        """)
        #expect(try symbol(zig, "Point").kind == "struct")
        #expect(try symbol(zig, "norm").container == "Point")
        #expect(try symbol(zig, "norm").kind == "method")
        #expect(try symbol(zig, "main").kind == "function")
        #expect(try symbol(zig, "limit").kind == "constant")
    }

    @Test("a Swift signature skips leading attribute lines, one-line or multi-line")
    func swiftSignatureSkipsAttributeLines() async throws {
        let all = try await symbols(.swift, "swift", """
        @MainActor
        final class Gen {}

        @discardableResult
        func run() -> Int { 0 }

        @available(macOS 14,
                   iOS 17, *)
        func modern() {}

        @MainActor final class Inline {}
        """)
        #expect(try symbol(all, "Gen").signature == "final class Gen {}")
        #expect(try symbol(all, "run").signature == "func run() -> Int { 0 }")
        #expect(try symbol(all, "modern").signature == "func modern() {}")
        #expect(try symbol(all, "Inline").signature == "@MainActor final class Inline {}")
    }

    @Test("Zig lists types nested in types, and their methods belong to the inner type")
    func zigNestedTypes() async throws {
        let zig = try await symbols(.zig, "zig", """
        const Node = struct {
            const Page = struct {
                x: i32,
                pub fn deinit(self: *Page) void {}
            };
            const Mode = enum { a, b };
            pub fn init() void {}
        };
        """)
        #expect(try symbol(zig, "Node").container == nil)
        let page = try symbol(zig, "Page", "struct")
        #expect(page.container == "Node")
        #expect(try symbol(zig, "Mode", "enum").container == "Node")
        #expect(try symbol(zig, "deinit").container == "Page")
        #expect(try symbol(zig, "init").container == "Node")
        #expect(zig.filter { $0.name == "Page" }.count == 1, "a nested type is not also a constant")
    }

    @Test("a language with no outline query lists no symbols")
    func noQueryNoSymbols() async throws {
        #expect(try await symbols(.markdown, "md", "# Title\n").isEmpty)
    }
}
