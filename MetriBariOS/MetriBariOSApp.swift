import MetriBarKit
import SwiftUI

@main
struct MetriBariOSApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
            let model = IOSDebugLaunch.makeModel() ?? AppModel()
        #else
            let model = AppModel()
        #endif
        _model = State(initialValue: model)
    }

    var body: some Scene {
        WindowGroup(for: WindowTarget.self) { $target in
            WindowRootView(target: $target) { root }
                .environment(model)
        } defaultValue: {
            WindowTarget()
        }
        .commands {
            IOSCommands()
        }
        // `AppModel` pauses and resumes polling by itself.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            BackgroundRefresh.schedule(for: model)
            #if DEBUG
                IOSDebugLaunch.fakeBackgroundRefresh(for: model)
            #endif
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) { [model] in
            await BackgroundRefresh.run(for: model)
        }
    }

    @ViewBuilder
    private var root: some View {
        #if DEBUG
            if let screen = IOSDebugLaunch.screen {
                IOSDebugScreen(name: screen)
            } else {
                AdaptiveRootView()
            }
        #else
            AdaptiveRootView()
        #endif
    }
}
