import Foundation
import SystemConfiguration

public struct SystemPrimaryInterfaceResolver: PrimaryInterfaceResolving {
    private static let sharedStore = LockedDynamicStore()

    public init() {}

    public func primaryInterfaceName() -> String? {
        let keys = ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"]
        return Self.sharedStore.withStore { store in
            for key in keys {
                guard let value = SCDynamicStoreCopyValue(store, key as CFString) as? NSDictionary,
                      let name = value["PrimaryInterface"] as? String,
                      !name.isEmpty else {
                    continue
                }
                return name
            }
            return nil
        }
    }
}

private final class LockedDynamicStore: @unchecked Sendable {
    private let lock = NSLock()
    private var store: SCDynamicStore?

    func withStore<T>(_ body: (SCDynamicStore?) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        if store == nil {
            store = SCDynamicStoreCreate(nil, "com.pulsebar.primary-interface" as CFString, nil, nil)
        }
        return body(store)
    }
}
