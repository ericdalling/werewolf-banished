import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

struct HostView: View {
    @StateObject private var host = HostRoom()

    var body: some View {
        ViewThatFits {
            HStack(alignment: .top, spacing: 28) { joining; game }
            ScrollView { VStack(spacing: 18) { joining; game } }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            Image("LanternCouncil")
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { Color.black.opacity(0.65) }
                .background(Color.black)
                .ignoresSafeArea()
        }
        .foregroundStyle(.white)
        .onAppear { host.open() }
    }

    private var joining: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Werewolf: Banished").font(.title.bold())
            if let url = host.joinURL {
                if let qr = qrImage(url) {
                    Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                        .frame(width: 156, height: 156).padding(8).background(.white)
                        .accessibilityLabel("QR code for the phone controller")
                }
                Text("Room \(host.roomCode)").font(.title2.monospacedDigit())
                Text(url.absoluteString.components(separatedBy: "?")[0]).font(.footnote)
            } else {
                Text("Connect to Wi-Fi and allow local network access.")
                Button("Refresh address") { host.refreshAddress() }
            }
        }
    }

    private var game: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(host.cue.isEmpty ? phaseTitle : host.cue).font(.headline)
            if let deadline = host.view.deadline {
                TimelineView(.periodic(from: .now, by: 0.25)) { context in
                    Text("\(max(0, Int(ceil(deadline.timeIntervalSince(context.date))))) s")
                        .font(.title.monospacedDigit())
                }
            }
            if host.view.paused { Text("Paused") }
            if host.view.phase == .reveal { Text("\(host.view.readyCount) ready") }
            ForEach(host.recoveryRequests) { request in
                VStack(alignment: .leading) {
                    Text("Reconnect request: \(host.name(request.seat))")
                    HStack {
                        Button("Approve") { host.decideRecovery(request, approve: true) }
                        Button("Deny") { host.decideRecovery(request, approve: false) }
                    }
                }
            }
            roster
            if !host.view.suspicion.isEmpty {
                Text("Suspicion · \(host.view.suspicion.reduce(0) { $0 + $1.count }) picks")
                Text(host.view.suspicion.filter { $0.id != host.view.victim }.map { "\(host.name($0.id)): \($0.count)" }.joined(separator: "  "))
                if let victim = host.view.victim, let picks = host.view.suspicion.first(where: { $0.id == victim }) {
                    Text("\(picks.count) picks for the victim")
                }
            }
            if !host.view.votes.isEmpty {
                Text("Banishment · " + host.view.votes.map { "\(host.name($0.id)): \($0.count)" }.joined(separator: "  "))
            }
            if let error = host.error { Text(error).foregroundStyle(.orange) }
            HStack {
                if host.view.phase == .lobby {
                    Button("Start game") { host.start() }
                        .disabled((try? Game.roles(for: host.view.seats.count)) == nil)
                }
                if [.announcement, .result].contains(host.view.phase) { Button("Continue") { host.continueReveal() } }
                if host.view.phase == .discussion { Button("Open banishment vote") { host.endDiscussion() } }
                if host.view.paused { Button("Resume") { host.resume() } }
                else if host.view.deadline != nil { Button("Pause") { host.pause() } }
                if host.view.phase == .finished {
                    Button("Rematch") { host.start() }
                    Button("Return to lobby") { host.lobby() }
                }
            }
        }
    }

    private var phaseTitle: String {
        switch host.view.phase {
        case .lobby: return "Join with 4 or 6–20 players"
        case .reveal: return "Check your role and tap Ready"
        case .suspicion, .firstChoice, .finalChoice, .speaker: return "Make your private choice"
        case .discussion: return "Roundtable"
        default: return host.view.phase.rawValue.capitalized
        }
    }

    private var roster: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading) {
            ForEach(host.view.seats, id: \.id) { seat in
                VStack(alignment: .leading) {
                    Text(host.name(seat.id)).strikethrough(!seat.alive)
                    if seat.alive && [.firstChoice, .finalChoice, .suspicion, .speaker, .ballot, .runoff].contains(host.view.phase) {
                        Button("Excuse missing action") { host.excuseMissingAction(seat.id) }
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
