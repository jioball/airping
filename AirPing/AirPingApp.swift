import SwiftUI

@main
struct AirPingApp: App {
    @StateObject private var engine = FinderEngine()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(engine)
        }
    }
}
