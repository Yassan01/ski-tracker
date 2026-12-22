import CoreImage.CIFilterBuiltins
import SkiCore
import SwiftUI

extension FriendPosition {
    var doing: String {
        switch phase {
        case .run: piste.map { "Skiing \($0.title)" } ?? "Skiing"
        case .lift: lift.map { "On \($0)" } ?? "On a lift"
        case .waiting: "Taking a break"
        }
    }

    func ago(_ now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(time) / 60)
        return minutes < 1 ? "now" : minutes < 60 ? "\(minutes) min ago" : "over an hour ago"
    }

    /// How to get there from where you are, for example "620 m away, 140 m higher".
    func way(from live: LiveState?) -> String? {
        guard let here = live?.place, let height = live?.altitude else { return nil }
        let units = Units.current, rise = altitude - height
        let distance = here.distance(to: place)
        if distance < 25, abs(rise) < 20 { return "Right next to you" }
        let away = "\(units.distanceText(distance)) away"
        return abs(rise) < 20 ? away : "\(away), \(units.distanceText(abs(rise))) \(rise > 0 ? "higher" : "lower")"
    }
}

/// A name tag on the map. It turns gray when the friend has probably moved on.
struct FriendPin: View {
    var friend: Friend
    var now: Date
    var selected = false
    private var fresh: Bool { friend.position.age(at: now) == .fresh }

    var body: some View {
        VStack(spacing: 3) {
            Text(friend.position.name)
                .font(.subheadline.bold())
                .lineLimit(1)
                .foregroundStyle(selected ? Palette.ink : .white)
                .padding(.horizontal, 11)
                .frame(maxWidth: 130, minHeight: 30)
                .fixedSize()
                .background(selected ? .white : fresh ? Palette.ink : Palette.muted, in: .capsule)
                .overlay(Capsule().strokeBorder(selected ? Palette.ink : .white, lineWidth: 2.5))
            Circle()
                .fill(fresh ? Palette.ink : Palette.muted)
                .stroke(.white, lineWidth: 2.5)
                .frame(width: 12, height: 12)
        }
        .shadow(color: Palette.ink.opacity(0.25), radius: 4, y: 2)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement()
        .accessibilityLabel("\(friend.position.name), \(friend.position.doing), \(friend.position.ago(now))")
    }
}

/// What the map shows about the friend you tapped.
struct FriendDetails: View {
    @Environment(AppModel.self) private var model
    var friend: Friend

    var body: some View {
        let position = friend.position
        HStack(spacing: 14) {
            FriendSign(name: position.name, size: 52)
            VStack(alignment: .leading, spacing: 0) {
                Text(position.name).font(.figure(32)).lineLimit(1).minimumScaleFactor(0.6)
                Text("\(position.doing), \(position.ago(model.friends.checked))").foregroundStyle(Palette.muted)
                if let way = position.way(from: model.live) { Text(way).fontWeight(.semibold) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct FriendSign: View {
    var name: String
    var size: CGFloat

    var body: some View {
        Text(name.prefix(1).uppercased())
            .font(.figure(size * 0.6))
            .foregroundStyle(Palette.ink)
            .frame(width: size, height: size)
            .background(Palette.soft, in: .circle)
            .accessibilityHidden(true)
    }
}

/// Everything about the group: joining, inviting, who is out, and leaving.
struct FriendsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var working = false
    @State private var asksToLeave = false

    private var friends: FriendsModel { model.friends }
    private var hasName: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let invite = friends.invite {
                    joining(invite)
                } else if let group = friends.group {
                    inside(group)
                } else {
                    beginning
                }
            }
            .padding(20)
        }
        .background(Palette.snow)
        .onAppear { name = friends.group?.name ?? name }
        .onDisappear { friends.invite = nil }
        .task {
            while !Task.isCancelled {
                await friends.refresh()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    private func title(_ text: String) -> some View {
        HStack {
            Text(text).font(.figure(44)).lineLimit(1).minimumScaleFactor(0.6)
            Spacer()
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.headline)
                .frame(width: 44, height: 44)
                .background(.white, in: .circle)
                .buttonStyle(.plain)
        }
    }

    // MARK: Not in a group

    @ViewBuilder private var beginning: some View {
        title("Ski together")
        Text("See each other on the map while you record. Your iPhone locks every position before it is sent, so not even the server can read it.")
        field("Your name", text: $name, example: "Anna").textContentType(.givenName)
        VStack(alignment: .leading, spacing: 8) {
            field("Friends server", text: $address, example: "ski.example.com")
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Text("Only the person who starts the group types this. Everyone else gets it with the invite.")
                .font(.footnote)
                .foregroundStyle(Palette.muted)
        }
        trouble
        button("Start a group", enabled: hasName && !address.isEmpty) { await friends.create(on: address, name: name) }
        Rectangle().fill(Palette.ink).frame(height: 2)
        HStack {
            Text("Got an invite? Open the link, or paste it here.").frame(maxWidth: .infinity, alignment: .leading)
            PasteButton(payloadType: String.self) { texts in
                Task { @MainActor in friends.open(texts.first ?? "") }
            }
            .buttonBorderShape(.capsule)
            .tint(Palette.ink)
        }
    }

    @ViewBuilder private func joining(_ invite: Invite) -> some View {
        title("Join friends")
        Text("Everyone in the group sees where you are while you record. You can turn that off at any time.")
        VStack(alignment: .leading, spacing: 4) {
            Text("Server").font(.subheadline).foregroundStyle(Palette.muted)
            Text(invite.server.host() ?? "").font(.headline)
        }
        if let group = friends.group, group.invite != invite {
            Text("You leave the group you are in now.").fontWeight(.semibold)
        }
        field("Your name", text: $name, example: "Anna").textContentType(.givenName)
        trouble
        button("Join", enabled: hasName) { await friends.join(invite, name: name) }
    }

    // MARK: In a group

    @ViewBuilder private func inside(_ group: FriendGroup) -> some View {
        title("Friends")
        trouble
        if friends.people.isEmpty {
            Text("Nobody else is out right now. Friends appear here when they record.").foregroundStyle(Palette.muted)
        } else {
            VStack(spacing: 0) { ForEach(friends.people) { row($0) } }
                .padding(.vertical, 8)
                .background(.white, in: .rect(cornerRadius: 28))
        }
        Toggle(isOn: Binding(get: { group.shares }, set: { friends.setShares($0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Share where I am").font(.headline)
                Text("Only while you record. Friends see you as \(group.name).").font(.subheadline).foregroundStyle(Palette.muted)
            }
        }
        .tint(Palette.ink)
        Rectangle().fill(Palette.ink).frame(height: 2)
        if let link = group.invite?.link {
            HStack(spacing: 18) {
                if let code = QRCode.image(link.absoluteString) {
                    Image(uiImage: code)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 132, height: 132)
                        .padding(10)
                        .background(.white, in: .rect(cornerRadius: 20))
                        .accessibilityLabel("Invite code to scan")
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Invite a friend").font(.headline)
                    Text("Let them scan this, or send the link. Anyone with it can see the group.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                    ShareLink("Send link", item: link).fontWeight(.semibold)
                }
            }
        }
        Button("Leave group", role: .destructive) { asksToLeave = true }
            .fontWeight(.semibold)
            .tint(.red)
            .frame(minHeight: 44)
            .confirmationDialog("Leave this group?", isPresented: $asksToLeave, titleVisibility: .visible) {
                Button("Leave group", role: .destructive) { friends.leave() }
            } message: {
                Text("Your position is removed, and you need a new invite to come back.")
            }
    }

    private func row(_ friend: Friend) -> some View {
        let position = friend.position
        return Button {
            friends.selected = friend.id
            model.tab = .map
            dismiss()
        } label: {
            HStack(spacing: 12) {
                FriendSign(name: position.name, size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text(position.name).font(.headline)
                    Text("\(position.doing), \(position.ago(friends.checked))").font(.subheadline).foregroundStyle(Palette.muted)
                    if let way = position.way(from: model.live) { Text(way).font(.subheadline.weight(.semibold)) }
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows them on the map")
    }

    // MARK: Pieces

    @ViewBuilder private var trouble: some View {
        if let problem = friends.problem {
            Label(problem, systemImage: "exclamationmark.triangle.fill").font(.subheadline.weight(.semibold))
        }
    }

    private func field(_ label: String, text: Binding<String>, example: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline).foregroundStyle(Palette.muted)
            TextField(label, text: text, prompt: Text(example))
                .font(.title3)
                .padding(.horizontal, 16)
                .frame(minHeight: 54)
                .background(.white, in: .rect(cornerRadius: 16))
        }
    }

    private func button(_ title: String, enabled: Bool, action: @escaping () async -> Void) -> some View {
        Button {
            working = true
            Task {
                await action()
                working = false
            }
        } label: {
            Text(working ? "One moment" : title)
                .font(.title3.bold())
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(enabled && !working ? Palette.ink : Palette.line, in: .rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .disabled(!enabled || working)
    }
}

enum QRCode {
    static func image(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let code = filter.outputImage, let image = CIContext().createCGImage(code, from: code.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
