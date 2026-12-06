import SwiftUI

@main
struct FtcDriverStationApp: App {
    @StateObject private var viewModel = DriverStationViewModel()

    var body: some Scene {
        WindowGroup {
            DriverStationView(vm: viewModel)
                .preferredColorScheme(.dark)
        }
    }
}
