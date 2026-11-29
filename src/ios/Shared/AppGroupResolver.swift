import Foundation

/// [T-sideload-app-group] The App Group this process can actually use.
///
/// The app, the share extension and the File Provider extension share data
/// through the App Group `group.com.openminis.app`. Tools that re-sign the app
/// with the user's own Apple ID (SideStore, AltStore, Sideloadly, …) cannot use
/// that identifier — it belongs to another team — so they register and entitle
/// a renamed group instead, typically `group.com.openminis.app.<TEAMID>`. With
/// the identifier hard-coded, `containerURL(forSecurityApplicationGroupIdentifier:)`
/// returned nil and the force-unwraps on it crashed the app at launch.
///
/// Resolution order: the original identifier when it is entitled (App Store /
/// TestFlight / a build signed with the original team); otherwise the groups
/// the re-signer recorded — `ALTAppGroups` in Info.plist (AltStore-family
/// tools) and the embedded provisioning profile's entitlements — preferring a
/// renamed form of the original; otherwise the original identifier, with
/// `containerURL` falling back to a private directory so nothing crashes.
///
/// Compiled into the app, the share extension and the File Provider extension.
/// Each resolves against its own bundle, which the re-signer entitles alike.
enum AppGroupResolver {
    static let defaultIdentifier = "group.com.openminis.app"

    static let identifier: String = resolve()

    /// The App Group container, or — when no App Group is usable at all — a
    /// directory in this process's own Library, so the app keeps working
    /// (without sharing files with its extensions) instead of crashing.
    static let containerURL: URL = {
        let fm = FileManager.default
        if let url = fm.containerURL(forSecurityApplicationGroupIdentifier: identifier) {
            return url
        }
        let fallback = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AppGroupFallback", isDirectory: true)
        try? fm.createDirectory(at: fallback, withIntermediateDirectories: true)
        NSLog("[AppGroup] no usable App Group (tried %@) — using private fallback %@", identifier, fallback.path)
        return fallback
    }()

    private static func resolve() -> String {
        let fm = FileManager.default
        if fm.containerURL(forSecurityApplicationGroupIdentifier: defaultIdentifier) != nil {
            return defaultIdentifier
        }
        var candidates: [String] = []
        if let groups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            candidates += groups
        }
        candidates += provisionedAppGroups()
        let renamed = candidates.filter { $0.hasPrefix(defaultIdentifier) }
        let others = candidates.filter { !$0.hasPrefix(defaultIdentifier) }
        for id in renamed + others where fm.containerURL(forSecurityApplicationGroupIdentifier: id) != nil {
            NSLog("[AppGroup] using re-signed App Group %@", id)
            return id
        }
        NSLog("[AppGroup] %@ is not entitled and no re-signed App Group was found", defaultIdentifier)
        return defaultIdentifier
    }

    /// `com.apple.security.application-groups` from the bundle's
    /// embedded.mobileprovision (empty without a profile).
    private static func provisionedAppGroups() -> [String] {
        (provisionedEntitlements()?["com.apple.security.application-groups"] as? [String]) ?? []
    }

    /// [T-sideload-icloud-gate] Whether this build may use the app's CloudKit
    /// container. Free-account re-signing (SideStore, AltStore) strips the iCloud
    /// entitlements, and `CKContainer(identifier:)` raises an uncaught exception
    /// without them, so iCloud sync must not start. Without an embedded profile
    /// (App Store / TestFlight) the entitlements cannot be read here and the
    /// build is assumed to be entitled, as before.
    static let iCloudContainerAvailable: Bool = {
        guard let entitlements = provisionedEntitlements() else { return true }
        let containers = (entitlements["com.apple.developer.icloud-container-identifiers"] as? [String]) ?? []
        let ok = containers.contains("iCloud.com.openminis.app") || containers.contains("*")
        if !ok {
            NSLog("[AppGroup] provisioning profile has no iCloud container entitlement — iCloud sync disabled")
        }
        return ok
    }()

    /// The `Entitlements` dictionary of the bundle's embedded.mobileprovision,
    /// or nil when there is none. The profile is a CMS envelope around an XML
    /// plist; the plist is cut out by its markers instead of verifying the
    /// signature — the values only decide what to attempt, and every App Group
    /// candidate is still checked with `containerURL` before it is used.
    private static func provisionedEntitlements() -> [String: Any]? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return nil }
        let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        else { return nil }
        return (plist["Entitlements"] as? [String: Any]) ?? [:]
    }
}
