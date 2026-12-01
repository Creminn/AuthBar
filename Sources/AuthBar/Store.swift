import Foundation
import Security
import SwiftUI

final class AccountStore: ObservableObject {
    @Published private(set) var accounts: [Account] = []
    @Published var now = Date()
    @AppStorage("pinnedID") var pinnedID: String = ""
    /// Kept out of the Keychain payload so its format (and existing accounts) stay untouched.
    @Published private(set) var favoriteIDs = Set(UserDefaults.standard.stringArray(forKey: "favoriteIDs") ?? []) {
        didSet { UserDefaults.standard.set(favoriteIDs.sorted(), forKey: "favoriteIDs") }
    }

    /// Custom order as account IDs. Also outside the Keychain, so reordering never rewrites secrets.
    @Published private(set) var order = UserDefaults.standard.stringArray(forKey: "accountOrder") ?? [] {
        didSet { UserDefaults.standard.set(order, forKey: "accountOrder") }
    }

    private var timer: Timer?
    private let service = "local.authbar.accounts"

    init() {
        accounts = load()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.now = Date() }
        RunLoop.main.add(timer!, forMode: .common)
    }

    var pinned: Account? { accounts.first { $0.id.uuidString == pinnedID } }

    /// All accounts in custom order, ignoring favorites.
    private var orderedAccounts: [Account] { Self.ordered(accounts, by: order) }

    func accounts(favorite: Bool) -> [Account] { orderedAccounts.filter { isFavorite($0) == favorite } }

    /// The accounts `a` can be reordered among: all favorites, or all others.
    func group(of a: Account) -> [Account] {
        accounts(favorite: isFavorite(a))
    }

    /// Moves `a` to a position within its own group.
    func move(_ a: Account, to index: Int) {
        guard let new = Self.moving(a, to: index, in: group(of: a), all: orderedAccounts) else { return }
        order = new.map(\.id.uuidString)
    }

    /// Accounts missing from `order` (e.g. newly added) go last, in their stored order.
    static func ordered(_ accounts: [Account], by order: [String]) -> [Account] {
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return accounts.enumerated().sorted {
            (rank[$0.element.id.uuidString] ?? .max, $0.offset) < (rank[$1.element.id.uuidString] ?? .max, $1.offset)
        }.map(\.element)
    }

    /// Permutes `group` within the slots it occupies in `all`, so the other group doesn't shift
    /// and toggling a favorite back restores its place. Returns nil if nothing would change.
    static func moving(_ a: Account, to index: Int, in group: [Account], all: [Account]) -> [Account]? {
        guard let from = group.firstIndex(where: { $0.id == a.id }),
              group.indices.contains(index), index != from else { return nil }
        var moved = group
        moved.insert(moved.remove(at: from), at: index)
        let ids = Set(group.map(\.id))
        var next = moved.makeIterator()
        return all.map { ids.contains($0.id) ? next.next()! : $0 }
    }

    func isFavorite(_ a: Account) -> Bool { favoriteIDs.contains(a.id.uuidString) }

    func toggleFavorite(_ a: Account) {
        if favoriteIDs.remove(a.id.uuidString) == nil { favoriteIDs.insert(a.id.uuidString) }
    }

    /// Returns how many new accounts were added.
    @discardableResult
    func add(_ new: [Account]) -> Int {
        let fresh = new.filter { n in !accounts.contains { $0.secret == n.secret && $0.name == n.name } }
        accounts += fresh
        save()
        return fresh.count
    }

    func delete(_ a: Account) {
        accounts.removeAll { $0.id == a.id }
        if pinnedID == a.id.uuidString { pinnedID = "" }
        favoriteIDs.remove(a.id.uuidString)
        order.removeAll { $0 == a.id.uuidString }
        save()
    }

    // MARK: Keychain

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "all"]
    }

    private func load() -> [Account] {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return [] }
        return (try? JSONDecoder().decode([Account].self, from: data)) ?? []
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            SecItemAdd(q as CFDictionary, nil)
        }
    }
}
