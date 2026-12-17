import Foundation
import SharedKit

/// Group G: the file-backed AES key shared by history and the derived vault.
enum FlowGroupG {
    static func run(tempRoot: URL) throws -> FlowGroupReport {
        let recorder = FlowRecorder(group: "g", title: "key-backed crypto service")
        let keyURL = tempRoot.appendingPathComponent("keys/history-v2.key")
        let otherKeyURL = tempRoot.appendingPathComponent("keys/other-v2.key")
        let plaintext = Data("price 5999 and 84.2 s".utf8)

        recorder.check(
            "首次使用前密钥文件不存在",
            !FileManager.default.fileExists(atPath: keyURL.path)
        )

        let first = try CryptoService(keyURL: keyURL)
        recorder.check(
            "首次使用后密钥文件已创建",
            FileManager.default.fileExists(atPath: keyURL.path)
        )
        let attributes = try FileManager.default.attributesOfItem(atPath: keyURL.path)
        recorder.equal("密钥文件为 32 字节", (attributes[.size] as? NSNumber)?.intValue ?? -1, 32)
        let permissions = FlowFiles.permissions(of: keyURL) ?? -1
        recorder.equal("密钥文件权限为 0600", permissions, 0o600)
        recorder.equal(
            "密钥文件不对同组与其他用户开放",
            permissions & 0o077,
            0
        )

        let sealed = try first.encrypt(plaintext)
        recorder.check("密文非空且与明文不同", !sealed.isEmpty && sealed != plaintext)
        recorder.check(
            "密文里不含明文片段",
            sealed.range(of: Data("5999".utf8)) == nil
        )

        let second = try CryptoService(keyURL: keyURL)
        recorder.equal("复用同一密钥文件可以解密", try second.decrypt(sealed), plaintext)
        recorder.equal(
            "同一密钥再次加密后仍可解密",
            try second.decrypt(try second.encrypt(plaintext)),
            plaintext
        )

        let other = try CryptoService(keyURL: otherKeyURL)
        recorder.check(
            "错钥解密失败",
            didThrow { _ = try other.decrypt(sealed) },
            "a second key file must not open the first key's ciphertext"
        )
        recorder.equal(
            "错钥自己的密文可以自解",
            try other.decrypt(try other.encrypt(plaintext)),
            plaintext
        )

        let otherPermissions = FlowFiles.permissions(of: otherKeyURL) ?? -1
        recorder.equal("第二把密钥文件权限同样为 0600", otherPermissions, 0o600)
        return recorder.report()
    }

    private static func didThrow(_ body: () throws -> Void) -> Bool {
        do {
            try body()
            return false
        } catch {
            return true
        }
    }
}
