import Foundation

/// Which accounts the user has used on which site. Kept in UserDefaults next to favorites
/// and order, so learning a site never rewrites the Keychain item. Holds no secrets.
final class SitePicks {
    private static let key = "sitePicks"
    private static let perSiteLimit = 8
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Anything that is not `[site: [uuid string]]` is ignored rather than trusted.
    private var all: [String: [String]] {
        get { (defaults.dictionary(forKey: Self.key) ?? [:]).compactMapValues { $0 as? [String] } }
        set { defaults.set(newValue, forKey: Self.key) }
    }

    /// Most recently used first.
    func accountIDs(for site: SiteKey) -> [UUID] {
        (all[site.storageKey] ?? []).compactMap(UUID.init(uuidString:))
    }

    func remember(_ id: UUID, for site: SiteKey) {
        var all = all
        let others = accountIDs(for: site).filter { $0 != id }
        all[site.storageKey] = ([id] + others).prefix(Self.perSiteLimit).map(\.uuidString)
        self.all = all
    }

    /// Undoes one pick: the account is no longer offered on this site.
    func forget(_ id: UUID, for site: SiteKey) {
        var all = all
        let kept = (all[site.storageKey] ?? []).filter { $0 != id.uuidString }
        all[site.storageKey] = kept.isEmpty ? nil : kept
        self.all = all
    }

    func forget(accountID: UUID) {
        all = all.compactMapValues { ids in
            let kept = ids.filter { $0 != accountID.uuidString }
            return kept.isEmpty ? nil : kept
        }
    }
}
