import Foundation
import CryptoKit

enum OTPAlgorithm: String, Codable { case sha1, sha256, sha512 }

struct Account: Codable, Identifiable, Hashable {
    var id = UUID()
    var issuer: String
    var name: String
    var secret: Data
    var algorithm: OTPAlgorithm = .sha1
    var digits: Int = 6
    var period: Int = 30

    var title: String { issuer.isEmpty ? name : issuer }
    var subtitle: String { issuer.isEmpty ? "" : name }
}

enum TOTP {
    static func code(for a: Account, at date: Date = Date()) -> String {
        var counter = (UInt64(date.timeIntervalSince1970) / UInt64(a.period)).bigEndian
        let msg = Data(bytes: &counter, count: 8)
        let key = SymmetricKey(data: a.secret)
        let mac: [UInt8]
        switch a.algorithm {
        case .sha1: mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: msg, using: key))
        case .sha256: mac = Array(HMAC<SHA256>.authenticationCode(for: msg, using: key))
        case .sha512: mac = Array(HMAC<SHA512>.authenticationCode(for: msg, using: key))
        }
        let o = Int(mac[mac.count - 1] & 0x0f)
        let bin = (UInt32(mac[o]) & 0x7f) << 24 | UInt32(mac[o + 1]) << 16 | UInt32(mac[o + 2]) << 8 | UInt32(mac[o + 3])
        var mod: UInt32 = 1
        for _ in 0..<a.digits { mod *= 10 }
        let s = String(bin % mod)
        return String(repeating: "0", count: max(0, a.digits - s.count)) + s
    }

    static func remaining(_ a: Account, at date: Date = Date()) -> Int {
        a.period - Int(date.timeIntervalSince1970) % a.period
    }

    static func formatted(_ code: String) -> String {
        let mid = code.index(code.startIndex, offsetBy: code.count / 2)
        return code[..<mid] + " " + code[mid...]
    }
}

enum Base32 {
    static func decode(_ s: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var buffer: UInt64 = 0, bits = 0
        var out = Data()
        for ch in s.uppercased() where ch != "=" && !ch.isWhitespace && ch != "-" {
            guard let v = alphabet.firstIndex(of: ch) else { return nil }
            buffer = (buffer << 5) | UInt64(v)
            bits += 5
            if bits >= 8 {
                bits -= 8
                out.append(UInt8((buffer >> UInt64(bits)) & 0xff))
            }
        }
        return out.isEmpty ? nil : out
    }
}
