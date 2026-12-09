import MetriBarKit
import SwiftUI

/// Explains why a server cannot be read and offers the matching fix.
struct ProblemBanner: View {
    let problem: ConnectionProblem
    let monitor: ServerMonitor
    let onShowSettings: () -> Void

    @Environment(\.openURL) private var openURL
    /// A timeout can hide a missing local network permission.
    @State private var localNetworkDenied = false
    @State private var copied = false

    private var effectiveProblem: ConnectionProblem {
        localNetworkDenied ? .localNetworkDenied : problem
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                // The color is in the symbol; the text stays readable.
                Label {
                    Text(effectiveProblem.title)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor)
                }
                .font(.headline)
                Spacer(minLength: 8)
                Button(copied ? "Copied" : "Copy Details", action: copyDetails)
                    .buttonStyle(.borderless)
                    .compactControlSize()
                    .help("Copy diagnostic details without passwords or host name")
            }
            Text(effectiveProblem.advice(hasCredentials: monitor.config.username != nil))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            // Side by side when they fit, otherwise stacked (long German labels).
            ViewThatFits(in: .horizontal) {
                HStack { actions }
                VStack(alignment: .leading) { actions }
            }
            .compactControlSize()
            #if os(iOS)
                .buttonStyle(.bordered)
            #endif
        }
        .padding(BannerStyle.padding)
        .background(.orange.opacity(0.1), in: BannerStyle.shape)
        .task(id: problem) {
            localNetworkDenied = false
            if problem.mayBeLocalNetworkPermission {
                localNetworkDenied = await LocalNetworkCheck.isDenied(for: monitor.config.url) == true
            }
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }

    @ViewBuilder
    private var actions: some View {
        if effectiveProblem == .localNetworkDenied {
            Button("Open Privacy Settings") { openURL(LocalNetworkCheck.settingsURL) }
                .fixedSize()
        }
        if effectiveProblem.isFixedInSettings {
            Button("Server Settings…", action: onShowSettings)
                .fixedSize()
        }
        Button("Try Again") { monitor.refresh() }
            .fixedSize()
    }

    private func copyDetails() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let report = DiagnosticReport.make(for: monitor, includeHost: false, appVersion: version)
        Clipboard.copy(report)
        copied = true
    }
}

/// The shape and controls of the banners above the content.
enum BannerStyle {
    #if os(iOS)
        static let padding: CGFloat = 14
        /// As round as the cards next to it.
        static let shape = ConcentricRectangle(corners: .concentric(minimum: .fixed(20)), isUniform: true)
    #else
        static let padding: CGFloat = 10
        static let shape = ConcentricRectangle(corners: .concentric(minimum: .fixed(8)), isUniform: true)
    #endif
}

extension View {
    /// Small controls on the Mac, where banners sit in a dense menu bar
    /// window; regular ones on iPhone and iPad, so every button keeps a
    /// touch target of 44 points.
    func compactControlSize() -> some View {
        #if os(macOS)
            controlSize(.small)
        #else
            self
        #endif
    }
}
