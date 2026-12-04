import Foundation
import CryptoKit
import CommonCrypto

enum BackupError: Error { case badPassword, corrupt }

/// File sao lưu = "MMB1" + salt(16) + AES-GCM(combined). Khóa lấy từ mật khẩu của người dùng qua PBKDF2.
/// Không đi qua server nào: người dùng tự lưu file vào Files/iCloud Drive của họ.
enum BackupService {
    private static let magic = Data("MMB1".utf8)
    private static let rounds: UInt32 = 310_000

    static func seal(_ payload: BackupPayload, password: String) throws -> Data {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let plain = try enc.encode(payload)
        var salt = Data(count: 16)
        let rc = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard rc == errSecSuccess else { throw BackupError.corrupt }
        let key = try derive(password, salt: salt)
        guard let combined = try AES.GCM.seal(plain, using: key).combined else { throw BackupError.corrupt }
        return magic + salt + combined
    }

    static func open(_ file: Data, password: String) throws -> BackupPayload {
        guard file.count > 4 + 16 + 28, file.prefix(4) == magic else { throw BackupError.corrupt }
        let salt = file.subdata(in: 4..<20)
        let body = file.subdata(in: 20..<file.count)
        let key = try derive(password, salt: salt)
        let plain: Data
        do { plain = try AES.GCM.open(try AES.GCM.SealedBox(combined: body), using: key) }
        catch { throw BackupError.badPassword }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try dec.decode(BackupPayload.self, from: plain)
    }

    private static func derive(_ password: String, salt: Data) throws -> SymmetricKey {
        var out = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { s in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count,
                                 s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, out.count)
        }
        guard status == kCCSuccess else { throw BackupError.corrupt }
        return SymmetricKey(data: out)
    }
}
