import Foundation
import PulseMoodCore
import Security

/// The Watch app writes it and the watch face reads it, through the keychain of this Watch. A free Apple account can't sign an App Group.
/// Both name the same keychain group first, so it is used without being named here.
struct FaceStore: TodayFile {
    private struct Failure: Error { let status: OSStatus }

    /// For the watch face.
    var reading: FaceContent.Reading {
        do { return .found(try load()) } catch {
            // This build may not use the keychain at all, so there is nothing to wait for.
            return (error as? Failure)?.status == errSecMissingEntitlement ? .failed : .failedForNow
        }
    }

    private var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "PulseMoodFace", kSecAttrAccount: "result", kSecUseDataProtectionKeychain: true]
    }

    func load() throws -> Data? {
        var found: CFTypeRef?
        let status = SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = found as? Data else { throw Failure(status: status) }
        return data
    }

    func save(_ data: Data) throws {
        // Never leaves this Watch. A watch face is also drawn while the Watch is locked, so it can be read then, after the first unlock.
        let content: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(item as CFDictionary, content as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(item.merging(content) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func delete() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
