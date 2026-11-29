import SwiftUI

struct StarOnGitHubLink: View {
    var font: Font = Typo.body

    var body: some View {
        ExternalLink("Star on GitHub", destination: AppUpdater.repositoryURL, font: font)
            .environment(\.openURL, OpenURLAction { _ in
                StarPrompt.shared.markAnswered()
                return .systemAction
            })
    }
}
