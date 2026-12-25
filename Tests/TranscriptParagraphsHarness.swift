import Foundation

// Pins how a conversation's transcript is laid out: breaks only between
// sentences, at the longest pause near by when the engine timed its words, and
// never a word changed. The samples are written the way the engines write.

@main
private enum TranscriptParagraphsHarness {
    static func main() throws {
        try samplesKeepTheirWords()
        try breaksAtSentenceCounts()
        try prefersTheLongestPause()
        try findsSentenceEnds()
        try leavesWhatIsLaidOut()
        try joinsParts()
        try cleansUp()
        try measuresPauses()
        print("Transcript paragraphs harness passed")
    }

    // MARK: - Samples

    private static let samples: [(name: String, text: String, isSplit: Bool)] = [
        ("English", """
            Okay, let's start with the budget. We're about 3.5 percent over because of the venue. Can we move the \
            date? I think so, let me ask Dr. Smith. Right, second thing, hiring. We have two people coming in on \
            Thursday, e.g. the designer from Berlin. "Is she free?" he asked. She is. We met at 9 a.m. Tuesday and \
            talked for an hour. So... maybe we can decide next week. J. Miller wants to join too. No. 5 on the list \
            is the release. We still have two blockers left, and Anna has the first one.
            """, true),
        ("German", """
            Also, fangen wir mit dem Budget an. Wir liegen ca. Vier Prozent drüber, wegen der Miete. Können wir den \
            Termin verschieben? Am 3. Mai geht es nicht, z.B. Wegen der Messe. Dann nehmen wir die Woche danach. \
            Frau Dr. Weber schreibt heute noch eine Mail. Gut, dann zum nächsten Punkt. Wir brauchen zwei neue Leute.
            """, true),
        ("Spanish", """
            Bueno, empezamos con el presupuesto. Estamos un cuatro por ciento por encima. ¿Podemos cambiar la fecha? \
            Creo que sí, lo pregunto hoy. ¡Perfecto! La Sra. García viene el jueves. Después hablamos de la versión \
            nueva. Todavía quedan dos problemas por resolver.
            """, true),
        ("French", """
            Bon, on commence par le budget. On dépasse de quatre pour cent à cause de la salle. Est-ce qu'on peut \
            changer la date ? Je pense que oui. Mme. Laurent arrive jeudi. « On verra bien. » Ensuite on parle de la \
            nouvelle version. Il reste encore deux problèmes à régler.
            """, true),
        ("Russian", """
            Так, начнём с бюджета. Мы вышли за рамки на четыре процента. Можно перенести дату? Думаю, да, я спрошу. \
            Это сделал я. Потом поговорим про новую версию, т.е. Про релиз. Осталось две ошибки. Первую смотрит Анна, \
            вторую пока никто не трогал. Ещё в четверг придут два человека на собеседование. Один из них дизайнер.
            """, true),
        ("Armenian", """
            Սկսենք բյուջեից։ Մենք չորս տոկոսով ավել ենք ծախսել։ Կարո՞ղ ենք տեղափոխել օրը։ Կարծում եմ՝ այո։ Հետո \
            խոսենք նոր տարբերակի մասին։ Երկու խնդիր է մնացել։ Առաջինով Աննան է զբաղվում, երկրորդին դեռ ոչ ոք չի նայել։
            """, true),
        ("Hindi", """
            चलिए बजट से शुरू करते हैं। हम चार प्रतिशत ऊपर हैं क्योंकि जगह महंगी है। क्या हम तारीख बदल सकते हैं? मुझे लगता है हाँ। \
            फिर नई रिलीज़ की बात करते हैं। अभी दो समस्याएँ बाकी हैं। पहली अन्ना देख रही है, दूसरी को अभी किसी ने नहीं छुआ।
            """, true),
        ("Arabic", """
            حسنا، لنبدأ بالميزانية. تجاوزنا الميزانية بأربعة في المئة بسبب القاعة. هل يمكننا تغيير الموعد؟ أعتقد ذلك، سأسأل \
            اليوم. ثم نتحدث عن الإصدار الجديد. ما زالت هناك مشكلتان. الأولى عند آنا، والثانية لم يلمسها أحد بعد.
            """, true),
        ("Chinese", """
            我们先说预算吧。因为场地的原因，我们大概超了百分之四。日期可以改吗？我觉得可以，我今天去问一下。第二件事是招人。\
            星期四有两个人来面试。“她是设计师吗？”他问。对，她从柏林来。然后是新版本。现在还有两个问题没有解决！安娜在看第一个。
            """, true),
        ("Japanese", """
            まず予算の話から始めましょう。会場の関係で四パーセントほどオーバーしています。日程は変えられますか？たぶん大丈夫です。\
            今日確認します。次は採用です。木曜日に二人来ます。「彼女はデザイナーです。」と聞きました。まだ問題が二つ残っています。
            """, true),
        ("no punctuation", String(repeating: "so we talked about the budget and then the venue and ", count: 40), false),
        ("one line", "Thanks, bye.", false),
        ("nothing", "", false),
    ]

    private static func samplesKeepTheirWords() throws {
        for var sample in samples {
            // Said twice over, so each is well past one paragraph.
            if sample.isSplit { sample.text += " " + sample.text }
            let paragraphs = TranscriptParagraphs.split(sample.text)
            try check((paragraphs.count > 1) == sample.isSplit, "\(sample.name): \(paragraphs.count) paragraphs")
            // The words are 1 a second, with a long pause after every seventh.
            let words = sample.text.split(whereSeparator: \.isWhitespace).count
            let pauses = (0..<max(words - 1, 0)).map { $0 % 7 == 6 ? 0.9 : 0.1 }
            for (kind, result) in [("", paragraphs), (" timed", TranscriptParagraphs.split(sample.text, pauses: pauses))] {
                let joined = result.joined(separator: TranscriptParagraphs.separator)
                try check(letters(joined) == letters(sample.text), "\(sample.name)\(kind): the same text without the breaks")
                try check(TranscriptParagraphs.split(joined) == result || result.count < 2, "\(sample.name)\(kind): splitting twice changes nothing")
                for paragraph in result.dropLast() {
                    let end = paragraph.last { !"\"”’»」』）)".contains($0) }
                    try check(".!?。！？؟।։".contains(end ?? " "), "\(sample.name)\(kind): ends a sentence: \(paragraph.suffix(20))")
                }
                for paragraph in result.dropFirst() {
                    let first = paragraph.first { $0.isLetter || $0.isNumber }
                    try check(first?.isLowercase != true, "\(sample.name)\(kind): starts one: \(paragraph.prefix(20))")
                }
            }
        }
        for (name, inside) in [
            ("English", ["Dr. Smith", "e.g. the", "3.5", "\"Is she free?\" he", "9 a.m. Tuesday", "So... maybe", "J. Miller", "No. 5"]),
            ("German", ["ca. Vier", "3. Mai", "z.B. Wegen", "Dr. Weber"]),
            ("Spanish", ["Sra. García"]), ("French", ["Mme. Laurent"]), ("Russian", ["т.е. Про"]),
        ] {
            // Every sentence end becomes a break when each is offered alone.
            let text = samples.first { $0.name == name }!.text
            for phrase in inside {
                let range = text.range(of: phrase)
                try check(range != nil, "\(name) sample holds \(phrase)")
                let words = text[range!].split(separator: " ")
                for (word, next) in zip(words, words.dropFirst()) {
                    let rest = text[word.endIndex...]
                    try check(!TranscriptParagraphs.endsSentence(word, before: rest), "\(name): no break before \(next) in \(phrase)")
                }
            }
        }
    }

    private static func letters(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    // MARK: - Where it breaks

    /// Sentences of 50 letters: "Sentence 01 aaa…a."
    private static func numbered(_ count: Int, length: Int = 50) -> [String] {
        (1...count).map { number in
            let lead = "Sentence \(number < 10 ? "0" : "")\(number) "
            return lead + String(repeating: "a", count: length - lead.count - 1) + "."
        }
    }

    /// How many sentences each paragraph holds. `pauses` are the silences
    /// after the numbered sentences, 0.1 where none is given.
    private static func sizes(_ sentences: [String], pauses: [Int: Double]? = nil) -> [Int] {
        let words = sentences.map { $0.split(separator: " ").count }
        var all: [Double] = []
        for (index, count) in words.enumerated() {
            all += Array(repeating: 0, count: count - 1) + [pauses?[index + 1] ?? 0.1]
        }
        let split = TranscriptParagraphs.split(sentences.joined(separator: " "), pauses: pauses == nil ? nil : all.dropLast())
        return split.map { $0.components(separatedBy: "Sentence").count - 1 }
    }

    private static func breaksAtSentenceCounts() throws {
        try check(sizes(numbered(9)) == [3, 3, 3], "three sentences each: \(sizes(numbered(9)))")
        try check(sizes(numbered(7)) == [3, 4], "no lone short sentence at the end: \(sizes(numbered(7)))")
        try check(sizes(numbered(12, length: 20)).first == 6, "short answers aren't paragraphs: \(sizes(numbered(12, length: 20)))")
        try check(sizes(numbered(4, length: 320)) == [1, 1, 1, 1], "a long sentence is enough: \(sizes(numbered(4, length: 320)))")
    }

    private static func prefersTheLongestPause() throws {
        try check(
            sizes(numbered(12), pauses: [4: 0.5, 5: 0.9]) == [5, 7],
            "the longest of the near ones, then none is clear: \(sizes(numbered(12), pauses: [4: 0.5, 5: 0.9]))"
        )
        try check(sizes(numbered(12), pauses: [1: 2, 2: 2, 8: 0.5]) == [8, 4], "too early to break, then the first clear pause")
        let steady = sizes(numbered(40), pauses: [:])
        try check(steady.allSatisfy { $0 <= 16 } && steady.count > 2, "no pause at all still breaks by the longest length: \(steady)")
        try check(sizes(numbered(40), pauses: [13: 0.25]).first == 13, "then at the longest pause there was")
        // What Remove Silence leaves of any pause, as Parakeet's times put it.
        try check(sizes(numbered(9), pauses: [4: 0.5]) == [4, 5], "a pause cut to a second still counts")
        let text = numbered(9).joined(separator: " ")
        try check(
            TranscriptParagraphs.split(text, pauses: [9, 9]) .count > 1,
            "timings that don't fit the words don't stop it"
        )
    }

    private static func findsSentenceEnds() throws {
        func ends(_ word: String, _ rest: String) -> Bool { TranscriptParagraphs.endsSentence(word[...], before: rest[...]) }
        for (word, rest) in [
            ("done.", " Next"), ("done?", " Next"), ("done!", " 5 more"), ("done.\"", " Next"), ("(done.)", " Next"),
            ("2026.", " Then"), ("3.5.", " Then"), ("No.", " I won't"), ("done.", ""), ("done.", " \"Come on,\" she"),
            ("done.", " — Next"), ("я.", " Потом"), ("है।", " फिर"), ("الموعد؟", " أعتقد"), ("ہے۔", " پھر"), ("example.com.", " Then"),
        ] {
            try check(ends(word, rest), "\(word)|\(rest) ends a sentence")
        }
        for (word, rest) in [
            ("done", " Next"), ("done,", " Next"), ("done...", " Next"), ("done…", " Next"), ("etc.", " Next"),
            ("Prof.", " Ito"), ("U.S.", " Army"), ("approx.", " 5"), ("No.", " 5"), ("done.", " and then"), ("J.", " Smith"),
            ("12.", " März"), (".", " Next"), ("", " Next"),
        ] {
            try check(!ends(word, rest), "\(word)|\(rest) doesn't")
        }
    }

    private static func leavesWhatIsLaidOut() throws {
        let short = "- Is it done?\n- Yes.\n\n- Good."
        try check(TranscriptParagraphs.split(short) == ["- Is it done?", "- Yes.", "- Good."], "line breaks stay breaks")
        let long = numbered(20).joined(separator: " ")
        let mixed = TranscriptParagraphs.split("Intro.\n" + long)
        try check(mixed.first == "Intro." && mixed.count > 3, "a long line beside a short one is still split")

        var corrections = TermCorrections.Prepared([])
        let turns = "Speaker 1: \(long)\nSpeaker 2: Fine. Good. Then we ship. Thanks."
        let processed = TranscriptParagraphs.process(TimedTranscript(text: turns), corrections: &corrections)
        try check(processed == turns, "speaker turns are untouched")
    }

    private static func joinsParts() throws {
        let join = TranscriptParagraphs.join
        try check(join(["We agreed.", "Next topic."]) == "We agreed.\n\nNext topic.", "a new part after a sentence")
        try check(join(["and then we", "went home."]) == "and then we went home.", "a sentence that runs on")
        try check(join(["We met Dr.", "Smith."]) == "We met Dr. Smith.", "an abbreviation at the cut")
        try check(join(["It was late.", "but we stayed."]) == "It was late. but we stayed.", "a full stop the cut made up")
        try check(join([" One.", "", "  ", "Two. "]) == "One.\n\nTwo.", "empty parts")
        try check(join([]).isEmpty && join(["", " "]).isEmpty, "nothing")
        try check(
            join(["We agreed.", "[untranscribed 10:00–20:00]", "Next."]) == "We agreed. [untranscribed 10:00–20:00] Next.",
            "a marker for a missing part stays in the line"
        )
    }

    private static func cleansUp() throws {
        let text = numbered(6).joined(separator: " ").replacingOccurrences(of: "Sentence 05", with: "Git hub 05 ,")
        var corrections = TermCorrections.Prepared([TermCorrection(heard: "git hub", replacement: "GitHub")])
        let processed = TranscriptParagraphs.process(TimedTranscript(text: text), corrections: &corrections)
        try check(processed.components(separatedBy: "\n\n").count == 2, "the breaks are still there: \(processed)")
        try check(processed.contains("GitHub 05, aaa"), "beside corrections and spacing: \(processed)")
        try check(corrections.fixes.values.reduce(0, +) == 1, "each fix counted once")

        let later = "and so on. " + numbered(6).joined(separator: " ")
        let continued = TranscriptParagraphs.process(TimedTranscript(text: later), capitalizeFirst: false, corrections: &corrections)
        try check(continued.hasPrefix("and so on. "), "a later part keeps its opening case")
    }

    private static func measuresPauses() throws {
        func piece(_ text: String, _ start: Double, _ end: Double) -> TranscriptParagraphs.TimedPiece {
            .init(text: text, start: start, end: end)
        }
        // "We ship." 1.2 s "Next, 3.5 more", the full stop timed at the end of
        // the silence it stands for.
        let pauses = TranscriptParagraphs.pauses(in: [
            piece(" We", 0, 0.2), piece(" sh", 0.3, 0.4), piece("ip", 0.4, 0.6), piece(".", 1.6, 1.8),
            piece(" Next", 1.8, 2.0), piece(",", 2.0, 2.1), piece(" 3", 2.3, 2.4), piece(".", 2.4, 2.5),
            piece("5", 2.5, 2.6), piece(" ", 2.6, 2.7), piece("more", 2.7, 2.9),
        ])
        try check(pauses.count == 4, "one between every two words: \(pauses)")
        try check(zip(pauses, [0.1, 1.2, 0.3, 0.1]).allSatisfy { abs($0 - $1) < 0.001 }, "from sound to sound: \(pauses)")
        try check(TranscriptParagraphs.pauses(in: []).isEmpty, "no words")
    }

    private static func check(_ condition: Bool, _ message: String) throws {
        guard condition else { throw Failure(description: message) }
    }

    private struct Failure: Error, CustomStringConvertible { let description: String }
}
