import Foundation
import Security
import SwiftUI

final class AccountStore: ObservableObject {
    @Published private(set) var accounts: [Account] = []
    /// Set when saved accounts couldn't be read; adding and deleting are blocked until `reload()` works.
    @Published private(set) var loadError: String?
    @Published private(set) var saveError: String?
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

    /// Sites each account has been used on, for autofill. Not secret, so also outside the Keychain.
    let sitePicks: SitePicks

    private var timer: Timer?
    private let storage: AccountStorage
    private var itemExists = false

    init(storage: AccountStorage = KeychainStorage(), sitePicks: SitePicks = SitePicks()) {
        self.storage = storage
        self.sitePicks = sitePicks
        reload()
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

    /// Returns how many new accounts were added, or nil if they couldn't be saved.
    func add(_ new: [Account]) -> Int? {
        let fresh = new.filter { n in !accounts.contains { $0.secret == n.secret && $0.name == n.name } }
        if fresh.isEmpty && loadError == nil { return 0 }
        return save(accounts + fresh) ? fresh.count : nil
    }

    func delete(_ a: Account) {
        guard save(accounts.filter { $0.id != a.id }) else { return }
        if pinnedID == a.id.uuidString { pinnedID = "" }
        favoriteIDs.remove(a.id.uuidString)
        order.removeAll { $0 == a.id.uuidString }
        sitePicks.forget(accountID: a.id)
    }

    // MARK: Persistence

    /// Reads the saved accounts. Anything other than a successful read, or confirmation that
    /// nothing is saved, sets `loadError`, which blocks saving so existing data can't be overwritten.
    func reload() {
        let (status, data) = storage.read()
        switch status {
        case errSecSuccess:
            guard let data, let decoded = try? JSONDecoder().decode([Account].self, from: data) else {
                loadError = "Kayıtlı hesap verisi okunamadı (biçim tanınmadı)."
                return
            }
            accounts = decoded
            itemExists = true
        case errSecItemNotFound:
            accounts = []
            itemExists = false
        default:
            loadError = "Anahtar Zinciri okunamadı: \(Self.describe(status))"
            return
        }
        loadError = nil
        saveError = nil
    }

    /// Writes first and only updates `accounts` once the write succeeds.
    private func save(_ new: [Account]) -> Bool {
        guard loadError == nil else { return false }
        guard let data = try? JSONEncoder().encode(new) else {
            saveError = "Hesaplar kaydedilemedi."
            return false
        }
        // If nothing was saved at load time, only ever create: adding fails on an existing item
        // instead of replacing it.
        let status = itemExists ? storage.update(data) : storage.add(data)
        guard status == errSecSuccess else {
            saveError = "Değişiklik kaydedilemedi: \(Self.describe(status))"
            return false
        }
        itemExists = true
        accounts = new
        saveError = nil
        return true
    }

    private static func describe(_ status: OSStatus) -> String {
        "\(SecCopyErrorMessageString(status, nil) as String? ?? "Bilinmeyen hata") (\(status))"
    }
}

protocol AccountStorage {
    func read() -> (OSStatus, Data?)
    /// Must fail, not overwrite, if an item already exists.
    func add(_ data: Data) -> OSStatus
    func update(_ data: Data) -> OSStatus
}

struct KeychainStorage: AccountStorage {
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.authbar.accounts",
         kSecAttrAccount as String: "all"]
    }

    func read() -> (OSStatus, Data?) {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        return (status, out as? Data)
    }

    func add(_ data: Data) -> OSStatus {
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        return SecItemAdd(q as CFDictionary, nil)
    }

    func update(_ data: Data) -> OSStatus {
        SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    }
}
