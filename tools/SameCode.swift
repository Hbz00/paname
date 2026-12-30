// Built by samecode.sh with the Swift toolchain's own parser.
import Foundation
import SwiftParser
import SwiftSyntax

// Compare bytes, including spelling and whitespace inside interpolations.
// Swift String equality alone would accept different Unicode normalizations.
private final class Literals: SyntaxVisitor {
    var bytes: [Data] = []

    override func visit(_ node: StringLiteralExprSyntax) -> SyntaxVisitorContinueKind {
        bytes.append(Data(node.trimmedDescription.utf8))
        return .skipChildren
    }
}

private struct Lexeme: Equatable {
    let kind: TokenKind
    let bytes: Data
}

private struct Snapshot {
    var tokens: [Lexeme] = []
    var comments: [Data] = []
    let strings: [Data]

    init(_ path: String) throws {
        let source = try String(contentsOfFile: path, encoding: .utf8)
        let tree = Parser.parse(source: source)
        guard !tree.hasError else {
            throw NSError(domain: "SwiftParser", code: 1, userInfo: [NSLocalizedDescriptionKey: "Syntax error in \(path)"])
        }
        let literals = Literals(viewMode: .sourceAccurate)
        literals.walk(tree)
        strings = literals.bytes

        for token in tree.tokens(viewMode: .sourceAccurate) {
            for piece in token.leadingTrivia + token.trailingTrivia {
                switch piece {
                case .lineComment(let s), .docLineComment(let s), .blockComment(let s), .docBlockComment(let s):
                    comments.append(Data(s.utf8))
                default: break
                }
            }
            switch token.tokenKind {
            case .semicolon
            where token.parent?.is(CodeBlockItemSyntax.self) == true
                || token.parent?.is(MemberBlockItemSyntax.self) == true:
                continue
            case .comma:
                switch token.nextToken(viewMode: .sourceAccurate)?.tokenKind {
                case .rightSquare, .rightParen, .rightBrace: continue
                default: break
                }
            default: break
            }
            tokens.append(Lexeme(kind: token.tokenKind, bytes: Data(token.text.utf8)))
        }
    }
}

private func compare<T: Equatable>(_ name: String, _ a: [T], _ b: [T], _ path: String) -> Bool {
    if a == b { return true }
    let index = zip(a, b).prefix(while: { $0 == $1 }).count
    print("\(path) \(name) differ at item \(index + 1) (counts \(a.count) and \(b.count))")
    return false
}

let args = CommandLine.arguments
var failures = 0, count = 0, comments = 0, strings = 0
for path in args.dropFirst(2) {
    do {
        let old = try Snapshot(args[1] + "/" + path)
        let new = try Snapshot(path)
        let code = compare("tokens", old.tokens, new.tokens, path)
        let notes = compare("comments", old.comments, new.comments, path)
        let literals = compare("strings", old.strings, new.strings, path)
        if !code || !notes || !literals { failures += 1 }
        count += old.tokens.count
        comments += old.comments.count
        strings += old.strings.count
    } catch {
        print(error.localizedDescription)
        failures += 1
    }
}
print("\(args.count - 2) files, \(count) tokens, \(comments) comments, \(strings) string literals. Failures: \(failures)")
exit(failures == 0 ? 0 : 1)
