//
//  SearchPicker+Parsing.swift
//  DecksFeature
//
//  Tokenizes and parses existing Anki filtered-deck search strings back into
//  structured picker selections while preserving unrecognized tokens verbatim.
//

import AnkiKit

extension SearchPicker {
    /// Parses known tags, decks, and card states from an existing search query.
    /// Unrecognized tokens (like `rated:7`, `prop:d>0.7`, `flag:1`, wildcards)
    /// are preserved untouched in `remainder`.
    static func parse(
        _ query: String,
        tags: [SearchPickerNode],
        decks: [SearchPickerNode],
        states: [SearchPickerNode] = stateNodes
    ) -> ParsedSearch {
        let tokens = tokenize(query)
        let stateMap = Dictionary(states.map { ($0.path.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        let tagMap = flattenedMap(tags)
        let deckMap = flattenedMap(decks)

        var selection: [SearchPickerNode: SearchPickerMode] = [:]
        var remaining: [String] = []

        for token in tokens {
            if token == "(" || token == ")" || isOperator(token) {
                remaining.append(token)
                continue
            }

            let isExcluded = token.hasPrefix("-")
            let body = isExcluded ? String(token.dropFirst()) : token
            let unquoted = unquoteAndUnescape(body)
            let mode: SearchPickerMode = isExcluded ? .exclude : .include

            if let node = stateMap[unquoted.lowercased()] {
                selection[node] = mode
            } else if let value = extractPrefixedValue("tag:", from: unquoted),
                      let node = tagMap[value.lowercased()] {
                selection[node] = mode
            } else if let value = extractPrefixedValue("deck:", from: unquoted),
                      let node = deckMap[value.lowercased()] {
                selection[node] = mode
            } else {
                remaining.append(token)
            }
        }

        let cleaned = cleanRemainingTokens(remaining)
        return ParsedSearch(selection: selection, remainder: formatTokens(cleaned))
    }

    // MARK: - Parsing helpers

    private static func flattenedMap(_ nodes: [SearchPickerNode]) -> [String: SearchPickerNode] {
        var map: [String: SearchPickerNode] = [:]
        func walk(_ list: [SearchPickerNode]) {
            for node in list {
                let key = node.path.lowercased()
                if map[key] == nil { map[key] = node }
                walk(node.children ?? [])
            }
        }
        walk(nodes)
        return map
    }

    private static func tokenize(_ query: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        var escaping = false

        func flush() {
            guard !current.isEmpty else { return }
            tokens.append(current)
            current = ""
        }

        for ch in query {
            if inQuotes {
                current.append(ch)
                if escaping {
                    escaping = false
                } else if ch == "\\" {
                    escaping = true
                } else if ch == "\"" {
                    inQuotes = false
                }
            } else if ch.isWhitespace {
                flush()
            } else if ch == "(" || ch == ")" {
                flush()
                tokens.append(String(ch))
            } else if ch == "\"" {
                inQuotes = true
                current.append(ch)
            } else {
                current.append(ch)
            }
        }
        flush()
        return tokens
    }

    private static func unquoteAndUnescape(_ text: String) -> String {
        guard text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") else {
            return text
        }
        return unescape(text.dropFirst().dropLast())
    }

    private static func unescape(_ text: Substring) -> String {
        var result = ""
        var escaping = false
        for ch in text {
            if escaping {
                result.append(ch)
                escaping = false
            } else if ch == "\\" {
                escaping = true
            } else {
                result.append(ch)
            }
        }
        if escaping { result.append("\\") }
        return result
    }

    private static func extractPrefixedValue(_ prefix: String, from text: String) -> String? {
        guard text.lowercased().hasPrefix(prefix) else { return nil }
        let raw = String(text.dropFirst(prefix.count))
        guard !raw.isEmpty else { return nil }
        return unquoteAndUnescape(raw)
    }

    private static func isOperator(_ token: String) -> Bool {
        let upper = token.uppercased()
        return upper == "OR" || upper == "AND"
    }

    private static func cleanRemainingTokens(_ initial: [String]) -> [String] {
        var tokens = initial
        var changed = true
        while changed {
            changed = false
            // 1. Strip dangling OR/AND operators.
            var next: [String] = []
            for i in tokens.indices {
                let tok = tokens[i]
                if isOperator(tok) {
                    let prev = next.last
                    let after = i + 1 < tokens.count ? tokens[i + 1] : nil
                    if prev == nil || after == nil || prev == "(" || after == ")" || prev.map(isOperator) == true || after.map(isOperator) == true {
                        changed = true
                        continue
                    }
                }
                next.append(tok)
            }
            tokens = next

            // 2. Strip empty () groups.
            var noEmpty: [String] = []
            var i = 0
            while i < tokens.count {
                if tokens[i] == "(", i + 1 < tokens.count, tokens[i + 1] == ")" {
                    i += 2
                    changed = true
                    continue
                }
                noEmpty.append(tokens[i])
                i += 1
            }
            tokens = noEmpty

            // 3. Unwrap single-token groups (foo).
            var unwrapped: [String] = []
            i = 0
            while i < tokens.count {
                if tokens[i] == "(",
                   i + 2 < tokens.count,
                   tokens[i + 1] != "(",
                   tokens[i + 1] != ")",
                   tokens[i + 2] == ")" {
                    unwrapped.append(tokens[i + 1])
                    i += 3
                    changed = true
                    continue
                }
                unwrapped.append(tokens[i])
                i += 1
            }
            tokens = unwrapped

            // 4. Drop any unmatched parentheses left over from partial/truncated queries.
            var stack: [Int] = []
            var removeIndices = Set<Int>()
            for (idx, tok) in tokens.enumerated() {
                if tok == "(" {
                    stack.append(idx)
                } else if tok == ")" {
                    if stack.isEmpty {
                        removeIndices.insert(idx)
                    } else {
                        stack.removeLast()
                    }
                }
            }
            removeIndices.formUnion(stack)
            if !removeIndices.isEmpty {
                tokens = tokens.enumerated().compactMap { removeIndices.contains($0.offset) ? nil : $0.element }
                changed = true
            }
        }
        return tokens
    }

    private static func formatTokens(_ tokens: [String]) -> String {
        var out = ""
        for tok in tokens {
            if out.isEmpty {
                out = tok
            } else if out.hasSuffix("(") || tok == ")" {
                out.append(tok)
            } else {
                out.append(" ")
                out.append(tok)
            }
        }
        return out
    }
}
