import AppKit
import SwiftUI

/// Recording Options' "Suggest recording for": which call apps bring the call
/// prompt up. One row that says who is left out, opening into a switch per
/// app, so Never for Slack on the prompt can be taken back here. Shown under
/// "Suggest recording when a call starts" and only while that is on.
///
/// Its rows are rows of the group it sits in, which draws the hairlines.
struct CallPromptAppsRows: View {
    @State private var isExpanded = false
    /// The catalog's apps installed here, with their icons. Asked of
    /// LaunchServices once as the row appears, not on every pass.
    @State private var icons: [String: NSImage] = [:]
    @Environment(\.motion) private var motion
    private var controller: CallPromptController { .shared }

    var body: some View {
        let silenced = controller.silencedAppIDs
        let apps = CallPromptSilence.listed(silenced: silenced) { icons[$0.id] != nil }
        disclosureRow(summary: CallPromptSilence.summary(listed: apps, silenced: silenced))
            .onAppear(perform: loadIcons)
            .settingsDisclosure(SettingsIndex.Disclosure.callPromptApps, isExpanded: $isExpanded)
        if isExpanded {
            ForEach(apps, id: \.id) { app in
                appRow(app)
            }
        }
    }

    /// The whole row is the button, as Recording Options' own is.
    private func disclosureRow(summary: String) -> some View {
        Button {
            withAnimation(motion.layout) { isExpanded.toggle() }
        } label: {
            HStack(spacing: Space.s4) {
                Text("Suggest recording for")
                    .typo(.body)
                    .foregroundStyle(Palette.ink)
                    .fixedSize()
                Spacer(minLength: Space.s5)
                Text(summary)
                    .typo(.body)
                    .foregroundStyle(Palette.inkMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.right")
                    .font(Typo.captionMedium)
                    .foregroundStyle(Palette.inkMuted)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .accessibilityHidden(true)
            }
            .settingsRowPadding()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isExpanded ? "Hide the call apps" : "Choose which call apps to suggest recording for")
        .accessibilityLabel("Suggest recording for")
        .accessibilityValue("\(summary), \(isExpanded ? "expanded" : "collapsed")")
        .settingsAnchor("Suggest recording for")
    }

    private static let iconSize: CGFloat = 20

    private func appRow(_ app: CallApp) -> some View {
        HStack(spacing: Space.s4) {
            Group {
                if let icon = icons[app.id] {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .shadow(color: Palette.iconEdge, radius: 1, x: 0, y: 0.5)
                } else {
                    // Silenced, then uninstalled.
                    Image(systemName: "app.dashed")
                        .foregroundStyle(Palette.inkMuted)
                }
            }
            .frame(width: Self.iconSize, height: Self.iconSize)
            .accessibilityHidden(true)
            SettingsRowLabel(title: app.name, caption: Self.note(for: app))
                .frame(maxWidth: .infinity, alignment: .leading)
            SettingsSwitch(title: "Suggest recording for \(app.name)", isOn: suggests(app))
                .help("Suggest recording when a call starts in \(app.name)")
        }
        .settingsRowPadding()
        .accessibilityElement(children: .contain)
        .settingsDividerInset(FormMetrics.rowHorizontalPadding + Self.iconSize + Space.s4)
    }

    /// Safari's calls are captured by a WebKit process every WebKit app
    /// shares (`CallApp.Kind.browser`), so its switch speaks for them too.
    private static func note(for app: CallApp) -> String? {
        app.id == "safari" ? "Also covers other apps that show web pages with Safari's engine." : nil
    }

    private func suggests(_ app: CallApp) -> Binding<Bool> {
        Binding(
            get: { !controller.silencedAppIDs.contains(app.id) },
            set: { controller.setSilenced(!$0, for: app) }
        )
    }

    private func loadIcons() {
        var found: [String: NSImage] = [:]
        for app in CallApp.catalog {
            if let icon = CallPromptController.icon(for: app) { found[app.id] = icon }
        }
        icons = found
    }
}
