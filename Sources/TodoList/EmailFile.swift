import Foundation

/// Reads the subject of a saved email (.eml), for the chip's title.
enum EmailFile {
    /// The header subject, else the filename without `.eml`, else "Email".
    static func attachmentTitle(forEmailAt url: URL) -> String {
        if let subject = subject(ofEML: url) { return subject }
        let name = url.deletingPathExtension().lastPathComponent
        return name.isEmpty ? "Email" : name
    }

    static func subject(ofEML url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 64 * 1024) else { return nil }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return subject(fromHeaders: text)
    }

    /// The decoded `Subject:` header; stops at the blank line that ends the headers.
    static func subject(fromHeaders text: String) -> String? {
        var headers: [String] = []
        for line in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if line.isEmpty { break }
            if let first = line.first, first == " " || first == "\t", !headers.isEmpty {
                headers[headers.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
            } else {
                headers.append(line)
            }
        }
        guard let header = headers.first(where: { $0.lowercased().hasPrefix("subject:") }) else { return nil }
        let value = decodeEncodedWords(String(header.dropFirst("subject:".count))).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    /// RFC 2047: `=?charset?B|Q?text?=`. Whitespace between two encoded words is dropped.
    static func decodeEncodedWords(_ text: String) -> String {
        let pattern = try! NSRegularExpression(pattern: "=\\?([^?]+)\\?([BbQq])\\?([^?]*)\\?=")
        let ns = text as NSString
        var result = ""
        var cursor = 0
        var lastWasEncoded = false
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let between = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            if !(lastWasEncoded && between.trimmingCharacters(in: .whitespaces).isEmpty) { result += between }
            let charset = ns.substring(with: match.range(at: 1))
            let isBase64 = ns.substring(with: match.range(at: 2)).uppercased() == "B"
            let payload = ns.substring(with: match.range(at: 3))
            if let decoded = decodeWord(payload, base64: isBase64, charset: charset) {
                result += decoded
            } else {
                result += ns.substring(with: match.range)
            }
            cursor = match.range.location + match.range.length
            lastWasEncoded = true
        }
        result += ns.substring(from: cursor)
        return result
    }

    private static func decodeWord(_ payload: String, base64: Bool, charset: String) -> String? {
        let bytes: Data?
        if base64 {
            var padded = payload
            while padded.count % 4 != 0 { padded += "=" }
            bytes = Data(base64Encoded: padded)
        } else {
            var data = Data()
            var chars = Array(payload.utf8)[...]
            while let c = chars.popFirst() {
                if c == UInt8(ascii: "_") {
                    data.append(UInt8(ascii: " "))
                } else if c == UInt8(ascii: "="), chars.count >= 2,
                          let byte = UInt8(String(decoding: chars.prefix(2), as: UTF8.self), radix: 16) {
                    data.append(byte)
                    chars = chars.dropFirst(2)
                } else {
                    data.append(c)
                }
            }
            bytes = data
        }
        guard let bytes else { return nil }
        let cfEncoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
        let encoding = cfEncoding == kCFStringEncodingInvalidId
            ? String.Encoding.utf8
            : String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
        return String(data: bytes, encoding: encoding)
    }
}
