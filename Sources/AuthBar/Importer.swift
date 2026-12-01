import Foundation
import CoreImage
import AppKit
import Vision

enum Importer {
    /// Parses one or more otpauth:// or otpauth-migration:// URIs (one per line).
    static func parse(_ text: String) -> [Account] {
        text.split(whereSeparator: \.isNewline).flatMap { line -> [Account] in
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("otpauth-migration://") { return parseMigration(s) }
            if s.hasPrefix("otpauth://") { return parseOTPAuth(s).map { [$0] } ?? [] }
            return []
        }
    }

    static func parseOTPAuth(_ s: String) -> Account? {
        guard let c = URLComponents(string: s), c.host?.lowercased() == "totp" else { return nil }
        let q = Dictionary((c.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        guard let secret = q["secret"].flatMap(Base32.decode) else { return nil }
        var label = c.path.hasPrefix("/") ? String(c.path.dropFirst()) : c.path
        var issuer = q["issuer"] ?? ""
        if let r = label.range(of: ":") {
            if issuer.isEmpty { issuer = String(label[..<r.lowerBound]) }
            label = String(label[r.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        var a = Account(issuer: issuer, name: label, secret: secret)
        a.algorithm = OTPAlgorithm(rawValue: (q["algorithm"] ?? "sha1").lowercased()) ?? .sha1
        a.digits = Int(q["digits"] ?? "") ?? 6
        a.period = Int(q["period"] ?? "") ?? 30
        // Out-of-range values would crash code generation, on every launch once saved.
        guard (6...8).contains(a.digits), (1...3600).contains(a.period) else { return nil }
        return a
    }

    // Google Authenticator export: base64 protobuf MigrationPayload
    static func parseMigration(_ s: String) -> [Account] {
        guard let c = URLComponents(string: s),
              var b64 = c.queryItems?.first(where: { $0.name == "data" })?.value else { return [] }
        b64 = b64.replacingOccurrences(of: " ", with: "+")
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64) else { return [] }
        return Proto.fields(Array(data)).compactMap { f in
            guard f.number == 1, case .bytes(let b) = f.value else { return nil }
            return otpParameters(b)
        }
    }

    private static func otpParameters(_ bytes: [UInt8]) -> Account? {
        var secret = Data(), name = "", issuer = ""
        var algo: UInt64 = 1, digits: UInt64 = 1, type: UInt64 = 2
        for f in Proto.fields(bytes) {
            switch (f.number, f.value) {
            case (1, .bytes(let b)): secret = Data(b)
            case (2, .bytes(let b)): name = String(decoding: b, as: UTF8.self)
            case (3, .bytes(let b)): issuer = String(decoding: b, as: UTF8.self)
            case (4, .varint(let v)): algo = v
            case (5, .varint(let v)): digits = v
            case (6, .varint(let v)): type = v
            default: break
            }
        }
        guard !secret.isEmpty, type != 1 else { return nil } // HOTP not supported
        if !issuer.isEmpty, name.hasPrefix(issuer + ":") {
            name = String(name.dropFirst(issuer.count + 1)).trimmingCharacters(in: .whitespaces)
        }
        var a = Account(issuer: issuer, name: name, secret: secret)
        a.algorithm = [2: .sha256, 3: .sha512][algo] ?? .sha1
        a.digits = digits == 2 ? 8 : 6
        return a
    }

    static func qrStrings(in image: NSImage) -> [String] {
        guard let tiff = image.tiffRepresentation, let ci = CIImage(data: tiff),
              let det = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                   options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]) else { return [] }
        return det.features(in: ci).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }

    /// Same as above for a live camera frame; Vision copes better with blur and angles.
    static func qrStrings(in frame: CVPixelBuffer) -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try? VNImageRequestHandler(cvPixelBuffer: frame).perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }
}

private enum Proto {
    enum Value { case varint(UInt64), bytes([UInt8]) }
    struct Field { let number: Int; let value: Value }

    static func fields(_ b: [UInt8]) -> [Field] {
        var i = 0, out: [Field] = []
        func varint() -> UInt64? {
            var r: UInt64 = 0, shift: UInt64 = 0
            while i < b.count {
                let byte = b[i]; i += 1
                r |= UInt64(byte & 0x7f) << shift
                if byte & 0x80 == 0 { return r }
                shift += 7
                if shift > 63 { return nil }
            }
            return nil
        }
        while i < b.count, let key = varint() {
            let num = Int(key >> 3)
            switch key & 7 {
            case 0: guard let v = varint() else { return out }; out.append(Field(number: num, value: .varint(v)))
            case 2:
                guard let len = varint(), len <= UInt64(b.count - i) else { return out }
                out.append(Field(number: num, value: .bytes(Array(b[i..<i + Int(len)])))); i += Int(len)
            case 1: guard b.count - i >= 8 else { return out }; i += 8
            case 5: guard b.count - i >= 4 else { return out }; i += 4
            default: return out
            }
        }
        return out
    }
}
