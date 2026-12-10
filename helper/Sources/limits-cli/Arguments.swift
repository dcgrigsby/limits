import Foundation

/// Splits `--name value` options. Flags without a value are listed in
/// `flags`; anything else is an error, so a typo is never silently ignored.
struct ParsedOptions {
    private(set) var values: [String: String] = [:]
    private(set) var flags: Set<String> = []

    init(_ arguments: [String], valued: Set<String>, flags allowedFlags: Set<String>) throws {
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            var name = argument
            var inlineValue: String?
            if let equals = argument.firstIndex(of: "="), argument.hasPrefix("--") {
                name = String(argument[..<equals])
                inlineValue = String(argument[argument.index(after: equals)...])
            }
            if valued.contains(name) {
                guard let value = inlineValue ?? rest.popFirst() else {
                    throw UsageError("\(name) needs a value")
                }
                values[name] = value
            } else if allowedFlags.contains(name), inlineValue == nil {
                flags.insert(name)
            } else {
                throw UsageError("unexpected argument: \(argument)")
            }
        }
    }

    subscript(_ name: String) -> String? { values[name] }
}
