import Foundation

/// ElevenLabs' answer to a `ScribeRequest`, and how it becomes a transcript.
///
/// Only `text` is relied on. Words that are missing, or that don't read as
/// expected, cost the speaker labels and the pauses, never the transcript.
///
/// Foundation-only; `Tests/ScribeRequestHarness.swift` covers it.
nonisolated struct ScribeTranscript: Decodable, Sendable {
    /// A word, the space between two words, or a sound such as "(laughter)".
    /// Japanese, Chinese, Thai and others that don't put spaces between words
    /// have no space items.
    struct Word: Decodable, Sendable {
        let text: String
        let type: String?
        let start: Double?
        let end: Double?
        let speaker: String?

        private enum CodingKeys: String, CodingKey {
            case text, type, start, end
            case speaker = "speaker_id"
        }

        var isBlank: Bool { text.allSatisfy(\.isWhitespace) }
        /// False for a mark on its own, such as "." or "–".
        var isSpoken: Bool { text.contains { $0.isLetter || $0.isNumber } }
        /// For a mark on its own: whether it belongs to the word after it, as
        /// "“", "「" and "¿" do. A currency sign does in "$100", and doesn't
        /// in "100 €", where the text before it ends in a number.
        func opens(after previous: Character?) -> Bool {
            guard let first = text.unicodeScalars.first(where: { !$0.properties.isWhitespace }) else { return false }
            switch first.properties.generalCategory {
            case .openPunctuation, .initialPunctuation: return true
            case .currencySymbol: return previous?.isNumber != true
            default: return "¿¡".unicodeScalars.contains(first)
            }
        }
    }

    let text: String
    let words: [Word]

    private enum CodingKeys: CodingKey { case text, words }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = try container.decode(String.self, forKey: .text).trimmingCharacters(in: .whitespacesAndNewlines)
        words = (try? container.decode([Word].self, forKey: .words)) ?? []
    }

    static func parse(_ data: Data) throws -> ScribeTranscript {
        do {
            return try JSONDecoder().decode(ScribeTranscript.self, from: data)
        } catch {
            throw TranscriptionEngineError.transcriptionFailed("Could not parse ElevenLabs response")
        }
    }

    /// The transcript of a conversation: a "Speaker N: …" line for each turn
    /// when several people speak, else the text with the pauses in it.
    var conversation: TimedTranscript {
        let turns = turns
        guard Set(turns.map(\.speaker)).count > 1 else { return TimedTranscript(text: text, pauses: pauses) }
        return TimedTranscript(text: DiarizedTranscript.format(segments: turns))
    }

    /// Each stretch of words from one speaker. A word nobody is named for
    /// stays with whoever is talking; before the first name, that is the first
    /// one named. So does a mark on its own, whoever it is put down to: it ends
    /// what was just said, and a line that began with it would lose its label
    /// when the transcript is cleaned up. One that opens goes to whoever says
    /// the next word.
    private var turns: [DiarizedTranscript.Segment] {
        let words = words.filter { $0.type != "audio_event" }
        var turns: [DiarizedTranscript.Segment] = []
        var speaker = words.lazy.filter(\.isSpoken).compactMap(\.speaker).first ?? DiarizedTranscript.textFallbackSpeaker
        for (index, word) in words.enumerated() {
            if word.isSpoken {
                speaker = word.speaker ?? speaker
            } else if word.opens(after: turns.last?.text.last { !$0.isWhitespace }) {
                speaker = words[index...].first(where: \.isSpoken)?.speaker ?? speaker
            }
            if !word.isBlank, turns.last?.speaker != speaker { turns.append(.init(speaker: speaker, text: "")) }
            guard var turn = turns.popLast() else { continue }
            for character in word.text {
                if !character.isWhitespace {
                    turn.text.append(character)
                } else if turn.text.last?.isWhitespace == false {
                    // One space, whatever stood there: a line break would end
                    // the turn's line.
                    turn.text.append(" ")
                }
            }
            turns.append(turn)
        }
        return turns
    }

    /// Nil unless every word is timed and there is a pause for each gap
    /// between the words of `text`. Nil too where a sentence ends with no gap
    /// after it, as in Chinese and Japanese: that one has no pause to compare,
    /// and the text would be laid out as if nobody ever paused.
    private var pauses: [Double]? {
        guard !endsSentencesWithoutSpace else { return nil }
        var pieces: [TranscriptParagraphs.TimedPiece] = []
        for word in words {
            if word.isBlank {
                pieces.append(.init(text: word.text, start: 0, end: 0))
            } else if let start = word.start, let end = word.end {
                pieces.append(.init(text: word.text, start: start, end: end))
            } else {
                return nil
            }
        }
        let pauses = TranscriptParagraphs.pauses(in: pieces)
        return pauses.count == text.split(whereSeparator: \.isWhitespace).count - 1 ? pauses : nil
    }

    /// Whether a Chinese or Japanese full stop has more text right behind it.
    private var endsSentencesWithoutSpace: Bool {
        text.split(whereSeparator: \.isWhitespace).contains { word in
            guard let end = word.firstIndex(where: { "。！？｡".contains($0) }) else { return false }
            return word[end...].contains { $0.isLetter || $0.isNumber }
        }
    }
}
