import SwiftUI

@main
struct FacetallyApp: App {
    @StateObject private var container = DIContainer()

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environmentObject(container)
        }
    }
}
