import SwiftUI

@main
struct WerewolfBanishedApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 24) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 70))
                    .foregroundStyle(.orange)
                Text("WEREWOLF").font(.largeTitle.bold())
                Text("BANISHED").font(.title2)
                #if os(tvOS)
                Text("Host experience")
                #else
                Text("Player experience")
                #endif
                Text("Development preview").font(.footnote)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 0.09, green: 0.07, blue: 0.06))
        }
    }
}
