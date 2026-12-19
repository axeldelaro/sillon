import SwiftUI

@main
public struct MarvinApp: App {
    @StateObject private var vm = MarvinViewModel()

    public init() {}

    public var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(vm)
                .preferredColorScheme(vm.palette.isDark ? .dark : .light)
        }
    }
}
