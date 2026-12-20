import Foundation
import JavaScriptCore

public enum PlayerJSSolverError: Error, Equatable {
    case functionNotFound
    case evaluationFailed
}

/// Best-effort evaluator for YouTube player JavaScript decipher/n-transform functions.
/// The iOS InnerTube player response usually ships direct stream URLs that need no
/// deciphering; this path covers ciphered responses whose player JS exposes the
/// classic `a=a.split("")` decipher function or an `enhanced_except` n-transform.
public enum PlayerJSSolver {
    public static func applyDecipher(_ s: String, playerJS: String) throws -> String {
        guard let name = decipherFunctionName(in: playerJS) else {
            throw PlayerJSSolverError.functionNotFound
        }
        return try call(name, argument: s, in: playerJS)
    }

    public static func transformN(_ n: String, playerJS: String) throws -> String {
        guard let name = nFunctionName(in: playerJS) else {
            throw PlayerJSSolverError.functionNotFound
        }
        return try call(name, argument: n, in: playerJS)
    }

    static func decipherFunctionName(in js: String) -> String? {
        let patterns = [
            #"([A-Za-z0-9_$]+)\s*=\s*function\s*\(\s*([A-Za-z0-9_$]+)\s*\)\s*\{\s*\2\s*=\s*\2\.split\(\s*""\s*\)"#,
            #"function\s+([A-Za-z0-9_$]+)\s*\(\s*([A-Za-z0-9_$]+)\s*\)\s*\{\s*\2\s*=\s*\2\.split\(\s*""\s*\)"#
        ]
        let ns = js as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: js, range: fullRange),
                  match.numberOfRanges >= 2 else {
                continue
            }
            let name = ns.substring(with: match.range(at: 1))
            if !name.isEmpty { return name }
        }
        return nil
    }

    static func nFunctionName(in js: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"([A-Za-z0-9_$]+)\s*=\s*function\s*\(\s*([A-Za-z0-9_$]+)\s*\)\s*\{"#
        ) else {
            return nil
        }
        let ns = js as NSString
        let matches = regex.matches(in: js, range: NSRange(location: 0, length: ns.length))
        for match in matches where match.numberOfRanges >= 2 {
            let braceStart = match.range.location + match.range.length - 1
            guard let body = functionBody(in: ns, braceStart: braceStart) else { continue }
            if body.contains("enhanced_except") {
                return ns.substring(with: match.range(at: 1))
            }
        }
        return nil
    }

    /// Returns the `{...}` block starting at `braceStart`, matching nested braces (ignoring string literals).
    static func functionBody(in text: NSString, braceStart: Int) -> String? {
        var depth = 0
        var index = braceStart
        var stringQuote: UInt16?
        let length = text.length
        while index < length {
            let character = text.character(at: index)
            if let quote = stringQuote {
                if character == 0x5C {
                    index += 2
                    continue
                }
                if character == quote {
                    stringQuote = nil
                }
            } else if character == 0x22 || character == 0x27 || character == 0x60 {
                stringQuote = character
            } else if character == 0x7B {
                depth += 1
            } else if character == 0x7D {
                depth -= 1
                if depth == 0 {
                    return text.substring(with: NSRange(location: braceStart, length: index - braceStart + 1))
                }
            }
            index += 1
        }
        return nil
    }

    static func jsStringLiteral(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x2028: out += "\\u2028"
            case 0x2029: out += "\\u2029"
            case 0..<0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
        return out
    }

    static func call(_ functionName: String, argument: String, in playerJS: String) throws -> String {
        guard let context = JSContext() else {
            throw PlayerJSSolverError.evaluationFailed
        }
        context.evaluateScript(playerJS)
        if context.exception != nil {
            throw PlayerJSSolverError.evaluationFailed
        }
        let script = "\(functionName)(\(jsStringLiteral(argument)))"
        guard let value = context.evaluateScript(script) else {
            throw PlayerJSSolverError.evaluationFailed
        }
        if context.exception != nil {
            throw PlayerJSSolverError.evaluationFailed
        }
        guard value.isString, let output = value.toString() else {
            throw PlayerJSSolverError.evaluationFailed
        }
        return output
    }
}
