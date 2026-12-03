import CryptoKit
import Foundation

/// Last-known responses, one file per request in Caches. The system may purge
/// them; that only costs an empty screen until the next successful load.
nonisolated enum ResponseCache {
    private static var directory: URL {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "responses")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func file(_ key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: digest)
    }

    static func write(_ data: Data, key: String) {
        try? data.write(to: file(key), options: .atomic)
    }

    static func read(key: String) -> Data? {
        try? Data(contentsOf: file(key))
    }

    static func clear() {
        try? FileManager.default.removeItem(at: directory)
    }
}
