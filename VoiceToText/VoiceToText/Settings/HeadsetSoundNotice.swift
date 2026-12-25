import SwiftUI

/// Under the Microphone row: this headset's sound will suffer while its
/// microphone records, and the way to keep it.
struct HeadsetSoundNotice: View {
    let warning: HeadsetSoundWarning

    var body: some View {
        HStack(alignment: .center, spacing: Space.s6) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
                Image(systemName: StatusLevel.warning.symbol)
                    .font(Typo.caption)
                    .foregroundStyle(StatusLevel.warning.tint)
                    .accessibilityHidden(true)
                Text(warning.message)
                    .typo(.caption)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let title = warning.actionTitle, let microphone = warning.builtInMicrophone {
                Button(title) { MicrophonePreference.select(microphone, in: .standard) }
                    .buttonTier(.secondary)
                    .fixedSize()
                    .help("Record from \(microphone.name) and keep listening on \(warning.headsetName)")
            }
        }
    }
}
