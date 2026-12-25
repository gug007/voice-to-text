import SwiftUI

/// The field a shortcut row shows while it captures: the keys held down, as
/// the row's own key cap, or the prompt while none are. As wide with keys as
/// without, so nothing in the row moves as they go down and up.
struct ShortcutCaptureField: View {
    let preview: HotkeyCapturePreview

    var body: some View {
        HStack(spacing: Space.s2) {
            if preview.keys.isEmpty {
                Text("Press a shortcut…")
                    .typo(.captionMedium)
                    .foregroundStyle(Palette.inkMuted)
            } else {
                Keycap(keys: preview.keys, style: .editable)
                if !preview.isWholeChord {
                    Text("…")
                        .typo(.captionMedium)
                        .foregroundStyle(Palette.inkMuted)
                        .accessibilityHidden(true)
                }
            }
        }
        .fixedSize()
        .padding(.horizontal, Space.s4)
        // The prompt's own width, and room for four modifiers and a key.
        .frame(minWidth: 132, minHeight: FormMetrics.iconButton)
        .background(
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(Palette.accent, lineWidth: 1.5)
        )
    }
}

/// Under a capturing row: whose the combination just pressed is, and a button
/// that sets a free one.
struct SystemShortcutRefusalNote: View {
    let refusal: SystemShortcutRefusal
    let onUse: (HotkeyBinding) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Space.s4) {
            Label {
                Self.drawn(refusal.message())
            } icon: {
                Image(systemName: StatusLevel.warning.symbol)
            }
            .typo(.caption)
            .foregroundStyle(Palette.signalWarn)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(refusal.message(name: Keycap.spokenName(for:)))
            if let suggestion = refusal.suggestion {
                Button {
                    onUse(suggestion)
                } label: {
                    Self.drawn("Use \(suggestion.displayKeys.joined())")
                }
                .buttonTier(.secondary)
                .controlSize(.small)
                .accessibilityLabel("Use \(Keycap.spokenName(for: suggestion.displayKeys))")
            }
        }
    }

    /// The text with its modifiers as symbols, as the key caps draw them: the
    /// character ⌃ renders as a small raised caret.
    private static func drawn(_ string: String) -> Text {
        string.reduce(Text(verbatim: "")) { text, character in
            if let symbol = Keycap.modifierSymbols[String(character)] {
                return text + Text(Image(systemName: symbol))
            }
            return text + Text(verbatim: String(character))
        }
    }
}
