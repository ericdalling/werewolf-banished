import CoreImage.CIFilterBuiltins
import ImageIO
import SwiftUI
import UIKit

struct HostView: View {
    @StateObject private var host: HostRoom

    init(host: HostRoom = HostRoom()) {
        _host = StateObject(wrappedValue: host)
    }
    @State private var roomQR: UIImage?
    private static let storyAtlases: [String: CGImage] = {
        let names = ["village-scenes", "village-portraits-01-10", "village-portraits-11-20"]
        return Dictionary(uniqueKeysWithValues: names.compactMap { name in
            guard let url = Bundle.main.resourceURL?.appendingPathComponent("ControllerWeb/art/\(name).webp"),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
            return (name, image)
        })
    }()

    var body: some View {
        GeometryReader { geometry in
            if geometry.size.width >= 700 {
                HStack(alignment: .top, spacing: 32) {
                    ScrollView { content }
                    joining.frame(width: 200)
                }
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    joining
                    ScrollView { content }
                }
            }
        }
        .padding(24)
        .background(Color(red: 0.12, green: 0.08, blue: 0.20).ignoresSafeArea())
        .foregroundStyle(.white)
        .onAppear { host.open() }
        .task(id: host.joinURL) { roomQR = host.joinURL.flatMap(qrImage) }
    }

    private var joining: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { qr; roomDetails }
            VStack(alignment: .leading, spacing: 12) { qr; roomDetails }
        }
        .padding(16)
        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private var qr: some View {
        if let roomQR {
            Image(uiImage: roomQR).interpolation(.none).resizable().scaledToFit()
                .frame(width: 128, height: 128).padding(8).background(.white)
                .accessibilityLabel("QR code for the phone controller")
        }
    }

    private var roomDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Room \(host.roomCode)").font(.title2.bold().monospacedDigit())
            if let url = host.joinURL {
                Text("Scan to join").font(.headline)
                Text(url.absoluteString.components(separatedBy: "?")[0]).font(.caption)
            } else {
                Button("Refresh network address") { host.refreshAddress() }
            }
        }
    }

    @ViewBuilder private var content: some View {
        if [.lobby, .reveal, .introductions, .openingRoundtable].contains(host.view.phase) {
            opening
        } else {
            game
        }
    }

    private var opening: some View {
        let view = host.view
        return VStack(alignment: .leading, spacing: 16) {
            Text("Werewolf: Banished").font(.headline).foregroundStyle(.yellow)
            switch view.phase {
            case .lobby:
                Text("Gather the village").font(.largeTitle.bold())
                storyImage("village-scenes", tile: 0, columns: 3, height: 185)
                Text("Join with 4–20 players.").font(.headline)
                roster
                Button("Start game") { host.start(minionMode: false) }
                    .disabled((try? Game.roles(for: view.seats.count)) == nil)
                if view.seats.count == 5 {
                    Button("Start with Minion") { host.start(minionMode: true) }
                }
            case .reveal:
                Text("Check your phone").font(.largeTitle.bold())
                Text("Look at your secret role privately, then tap Ready.")
                ProgressView(value: Double(view.readyCount), total: Double(max(1, view.seats.count)))
                    .tint(.yellow)
                Text("\(view.readyCount) of \(view.seats.count) ready").font(.headline)
            case .introductions:
                if let index = view.introductionIndex, let character = view.seats[index].character {
                    let seat = view.seats[index]
                    Text("Meet the \(character.name)").font(.largeTitle.bold())
                    HStack(alignment: .top, spacing: 20) {
                        storyImage(character.id < 10 ? "village-portraits-01-10" : "village-portraits-11-20",
                                   tile: character.id % 10, columns: 5, height: 180)
                            .frame(width: 180)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(index + 1) of \(view.seats.count)").font(.caption.bold())
                            Text(seat.name).font(.headline)
                            Text("“\(character.introduction)”")
                            Text("Introduce yourself, let someone read for you, or pass.").font(.callout)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button(index + 1 == view.seats.count ? "Open the roundtable" : "Next character") {
                        host.continueOpening(revision: view.revision)
                    }
                }
            case .openingRoundtable:
                Text("Opening roundtable").font(.largeTitle.bold())
                storyImage("village-scenes", tile: 1, columns: 3, height: 185)
                Text(Game.openingInvitation).font(.title2)
                Button("Continue") { host.continueOpening(revision: view.revision) }
            default: EmptyView()
            }
            recoveryControls
            if let error = host.error { Text(error).foregroundStyle(.orange) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
    }

    private func storyImage(_ atlas: String, tile: Int, columns: Int, height: CGFloat) -> some View {
        let rows = 2
        let image = Self.storyAtlases[atlas].flatMap { image in
            let width = image.width / columns
            let height = image.height / rows
            return image.cropping(to: CGRect(x: tile % columns * width, y: tile / columns * height,
                                            width: width, height: height))
        }
        return GeometryReader { geometry in
            if let image {
                Image(uiImage: UIImage(cgImage: image)).resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped().accessibilityHidden(true)
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var game: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(phaseTitle).font(.largeTitle.bold())
            if host.view.phase == .firstChoice {
                storyImage("village-scenes", tile: 2, columns: 3, height: 185)
            }
            if [.announcement, .discussion].contains(host.view.phase) {
                storyImage("village-scenes", tile: 3, columns: 3, height: 185)
            }
            if host.view.phase == .finished {
                storyImage("village-scenes", tile: 5, columns: 3, height: 185)
            }
            if !host.cue.isEmpty { Text(host.cue).font(.title2) }
            if host.view.paused { Text("Paused") }
            recoveryControls
            roster
            if !host.view.votes.isEmpty {
                Text("Banishment · " + host.view.votes.map { "\(host.name($0.id)): \($0.count)" }.joined(separator: "  "))
            }
            if let error = host.error { Text(error).foregroundStyle(.orange) }
            HStack {
                if host.view.phase == .announcement {
                    Button("Open the floor") { host.continueReveal() }.disabled(host.view.paused)
                }
                if host.view.phase == .result { Button("Continue") { host.continueReveal() } }
                if host.view.phase == .discussion {
                    Button("Open banishment vote") { host.endDiscussion() }.disabled(host.view.paused)
                }
                if host.view.paused { Button("Resume") { host.resume() } }
                else if host.canPause { Button("Pause") { host.pause() } }
                if host.view.phase == .finished {
                    Button("Rematch") { host.start() }
                    Button("Return to lobby") { host.lobby() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
    }

    private var recoveryControls: some View {
        ForEach(host.recoveryRequests) { request in
            VStack(alignment: .leading) {
                Text("Reconnect request: \(host.name(request.seat))")
                HStack {
                    Button("Approve") { host.decideRecovery(request, approve: true) }
                    Button("Deny") { host.decideRecovery(request, approve: false) }
                }
            }
        }
    }

    private var phaseTitle: String {
        switch host.view.phase {
        case .firstChoice: return "Night \(host.view.round)"
        case .announcement, .discussion: return "Dawn \(host.view.round)"
        case .ballot: return "Banishment vote"
        case .runoff: return "Runoff vote"
        case .result: return "Village result"
        case .finished: return "Game over"
        default: return host.view.phase.rawValue.capitalized
        }
    }

    private var roster: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading) {
            ForEach(host.view.seats, id: \.id) { seat in
                VStack(alignment: .leading) {
                    Text(host.name(seat.id)).strikethrough(!seat.alive)
                    if seat.alive && host.disconnectedSeats.contains(seat.id) {
                        Text("Phone disconnected").font(.caption).foregroundStyle(.yellow)
                        if host.canExcuse(seat.id) {
                            Button("Excuse missing action") { host.excuseMissingAction(seat.id) }
                        }
                    }
                    if let role = host.view.roles?[seat.id] { Text(role.rawValue.capitalized).font(.caption) }
                }
            }
        }
    }

    private func qrImage(_ url: URL) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        guard let image = filter.outputImage,
              let pixels = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: pixels)
    }
}
