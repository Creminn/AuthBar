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

    private var timer: Timer?
    private let service = "local.authbar.accounts"

    init() {
        accounts = load()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.now = Date() }
        RunLoop.main.add(timer!, forMode: .common)
    }

    var pinned: Account? { accounts.first { $0.id.uuidString == pinnedID } }

    /// Favorites first; the original order is kept within each group.
    var sortedAccounts: [Account] { Self.favoritesFirst(accounts, favoriteIDs) }

    static func favoritesFirst(_ accounts: [Account], _ ids: Set<String>) -> [Account] {
        accounts.filter { ids.contains($0.id.uuidString) } + accounts.filter { !ids.contains($0.id.uuidString) }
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
        save()
    }

    func move(from: IndexSet, to: Int) {
        accounts.move(fromOffsets: from, toOffset: to)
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
