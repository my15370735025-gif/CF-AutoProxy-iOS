import SwiftUI

@main
struct CFAutoProxyApp: App {
    @StateObject private var vpn = VPNManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vpn)
                .onOpenURL { url in
                    vpn.importFromURL(url)
                }
        }
    }
}
