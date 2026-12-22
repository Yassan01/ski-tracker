import CryptoKit
import Foundation
import SkiCore

/// The group you share your position with. Kept on this iPhone only.
struct FriendGroup: Codable, Hashable {
    var server: URL
    /// Known to everyone in the group, and to nobody else.
    var key: Data
    /// Known only to this iPhone. It proves to the server that this place in the group is yours.
    var memberKey: Data
    var name: String
    var shares = true
    /// True from the first position you send until the server has removed it again.
    var isVisible = false

    init(invite: Invite, name: String) {
        server = invite.server
        key = invite.key
        memberKey = Self.randomKey()
        self.name = name
    }

    var invite: Invite? { Invite(server: server, key: key) }

    static func randomKey() -> Data { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }
}

struct Friend: Identifiable, Hashable {
    var id: String
    var position: FriendPosition
}

/// Talks to the friends server. Everything it sends is locked first, so the server only passes on what it can't read.
struct FriendServer {
    enum Problem: Error { case full, unreachable }

    let id: String
    private let lock: SymmetricKey
    private let address: URL
    private let memberKey: String

    private static let session = URLSession(configuration: .ephemeral)

    init(_ group: FriendGroup) {
        let secret = SymmetricKey(data: group.key)
        func derive(_ use: String, bytes: Int) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, info: Data("Ski Tracker \(use)".utf8), outputByteCount: bytes)
        }
        func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
        let member = group.memberKey.base64url
        lock = derive("positions", bytes: 32)
        address = group.server.appending(path: "groups").appending(path: hex(derive("group", bytes: 16).withUnsafeBytes { Data($0) }))
        id = hex(Data(SHA256.hash(data: Data(member.utf8))).prefix(16))
        memberKey = member
    }

    /// Checks that an address belongs to a friends server, to catch typing mistakes.
    static func answers(at server: URL) async -> Bool {
        struct Health: Decodable { var app: String }
        let request = URLRequest(url: server.appending(path: "health"), timeoutInterval: 15)
        guard let (data, _) = try? await session.data(for: request) else { return false }
        return (try? JSONDecoder().decode(Health.self, from: data))?.app == "ski-friends"
    }

    /// Sends your position if there is one, and returns everyone else's.
    func exchange(_ position: FriendPosition?) async throws -> [Friend] {
        guard let position else { return try unlock(await send("GET", to: address)) }
        let box = try ChaChaPoly.seal(JSONEncoder().encode(position), using: lock, authenticating: Data(id.utf8)).combined
        return try unlock(await send("PUT", to: address.appending(path: id), box: box))
    }

    func remove() async throws {
        _ = try await send("DELETE", to: address.appending(path: id))
    }

    private struct Answer: Decodable {
        struct Member: Decodable {
            var id: String
            var box: String
        }
        var members: [Member]
    }

    /// Leaves out anything that wasn't locked with this group's key for that very member.
    private func unlock(_ data: Data) throws -> [Friend] {
        try JSONDecoder().decode(Answer.self, from: data).members.compactMap { member in
            guard member.id != id,
                  let data = Data(base64Encoded: member.box),
                  let box = try? ChaChaPoly.SealedBox(combined: data),
                  let text = try? ChaChaPoly.open(box, using: lock, authenticating: Data(member.id.utf8)),
                  var position = try? JSONDecoder().decode(FriendPosition.self, from: text) else { return nil }
            position.name = String(position.name.prefix(30))
            return Friend(id: member.id, position: position)
        }
    }

    private func send(_ method: String, to url: URL, box: Data? = nil) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = method
        request.setValue("SkiTracker/1.0", forHTTPHeaderField: "User-Agent")
        if method != "GET" { request.setValue("Bearer \(memberKey)", forHTTPHeaderField: "Authorization") }
        if let box {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(["box": box])
        }
        let (data, response) = try await Self.session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 409: throw Problem.full
        default: throw Problem.unreachable
        }
    }
}

@MainActor @Observable
final class FriendsModel {
    private(set) var group: FriendGroup?
    private(set) var problem: String?
    /// An invite that is waiting for your yes.
    var invite: Invite?
    var selected: Friend.ID?

    private var friends: [Friend] = []
    /// When the list was last looked at. Ages are measured against it.
    private(set) var checked = Date()
    private let store: DayStore
    private var isSharing = false
    private var busy = false
    private var lastSent = Date.distantPast
    private var lastPhase: RunDetector.Phase?

    /// Everyone who sent a position in the last two hours.
    var people: [Friend] { friends.filter { $0.position.age(at: checked) != .gone } }

    init(store: DayStore) {
        self.store = store
        group = store.load(FriendGroup.self, "friends")
    }

    // MARK: Group

    func open(_ link: String) {
        invite = Invite(link)
        problem = invite == nil ? "That isn't a complete invite link. Ask your friend to send it again." : nil
    }

    func create(on address: String, name: String) async {
        guard let server = Invite.server(from: address) else {
            problem = "That isn't a secure web address."
            return
        }
        guard await FriendServer.answers(at: server) else {
            problem = "There is no friends server at \(server.host() ?? address)."
            return
        }
        guard let invite = Invite(server: server, key: FriendGroup.randomKey()) else { return }
        await join(invite, name: name)
    }

    func join(_ invite: Invite, name: String) async {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        guard !name.isEmpty else { return }
        if group?.invite == invite {
            group?.name = name
        } else {
            leave()
            group = FriendGroup(invite: invite, name: name)
        }
        self.invite = nil
        problem = nil
        save()
        await refresh()
    }

    func leave() {
        guard let old = group else { return }
        group = nil
        friends = []
        selected = nil
        problem = nil
        isSharing = false
        save()
        guard old.isVisible else { return }
        Task {
            await waitForTurn()
            try? await FriendServer(old).remove()
        }
    }

    func setShares(_ on: Bool) {
        group?.shares = on
        save()
        if !on { stop() }
    }

    /// Writes null when there is no group, so the old keys don't stay behind.
    private func save() { store.store(group, "friends") }

    // MARK: Positions

    /// Called for every new position. Sends one every 30 seconds, and sooner when a run or lift begins.
    func share(_ live: LiveState) {
        guard let group, group.shares, !busy, let position = FriendPosition(name: group.name, live: live) else { return }
        guard Date().timeIntervalSince(lastSent) >= (live.phase == lastPhase ? 30 : 10) else { return }
        lastSent = Date()
        lastPhase = live.phase
        isSharing = true
        if !group.isVisible {
            self.group?.isVisible = true
            save()
        }
        Task { await exchange(position) }
    }

    /// Takes your position off the server. Without signal, it is tried again later, and the server forgets it after two hours.
    func stop() {
        isSharing = false
        lastSent = .distantPast
        Task { await withdraw() }
    }

    func refresh() async {
        guard group != nil else { return }
        await exchange(nil)
        if !isSharing { await withdraw() }
    }

    private func withdraw() async {
        await waitForTurn()
        guard let group, group.isVisible, !isSharing else { return }
        busy = true
        defer { busy = false }
        guard (try? await FriendServer(group).remove()) != nil, self.group?.memberKey == group.memberKey else { return }
        self.group?.isVisible = false
        save()
    }

    private func exchange(_ position: FriendPosition?) async {
        await waitForTurn()
        guard let group, position == nil || isSharing else { return }
        busy = true
        defer { busy = false }
        do {
            let found = try await FriendServer(group).exchange(position)
            guard self.group?.memberKey == group.memberKey else { return }
            let known = Dictionary(friends.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            friends = found
                .map { new in known[new.id].map { $0.position.time > new.position.time ? $0 : new } ?? new }
                .sorted { $0.position.name.localizedStandardCompare($1.position.name) == .orderedAscending }
            problem = nil
        } catch {
            guard !Task.isCancelled, self.group?.memberKey == group.memberKey else { return }
            if case FriendServer.Problem.full = error {
                problem = "This group is full."
            } else {
                problem = "No connection, so positions may be out of date."
            }
        }
        checked = Date()
    }

    private func waitForTurn() async {
        while busy { try? await Task.sleep(for: .milliseconds(100)) }
    }

    // MARK: Demo

    /// Sends three made-up friends through a real server and reads them back.
    func showDemo(on server: URL, live: LiveState) async {
        guard let invite = Invite(server: server, key: FriendGroup.randomKey()) else { return }
        for (name, minute, age) in [("Anna", 840.0, 20.0), ("Ben", 604, 130), ("Zsófi", 573, 840)] {
            let there = Demo.engine(on: Date(), until: minute).live
            guard var position = FriendPosition(name: name, live: there) else { continue }
            position.time = Date().addingTimeInterval(-age)
            _ = try? await FriendServer(FriendGroup(invite: invite, name: name)).exchange(position)
        }
        // Locked with another key, so it must not show up.
        if var stranger = FriendPosition(name: "Stranger", live: live) {
            stranger.time = Date()
            var other = FriendGroup(invite: invite, name: "Stranger")
            other.key = FriendGroup.randomKey()
            _ = try? await FriendServer(other).exchange(stranger)
        }
        group = FriendGroup(invite: invite, name: "Me")
        lastSent = .distantPast
        share(live)
        try? await Task.sleep(for: .milliseconds(300))
        await refresh()
        ScreenshotSignal.note("\(people.count) friends, \(problem ?? "no problem")")
    }
}
