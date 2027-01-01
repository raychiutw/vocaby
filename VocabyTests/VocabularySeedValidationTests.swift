import AVFAudio
import XCTest
@testable import Vocaby

/// 只有語系的假語音，讓測試不必喚醒模擬器的語音服務。
private final class StubVoice: AVSpeechSynthesisVoice, @unchecked Sendable {
    private let stubLanguage: String

    init(language: String) {
        stubLanguage = language
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var language: String { stubLanguage }
}

final class VocabularySeedValidationTests: XCTestCase {
    func testVoiceChoicePrefersRequestedLocaleOverEarlierEnglishVoice() {
        XCTAssertEqual(
            PronunciationSpeaker.chooseVoice(fromLanguages: ["en-GB", "en-US", "en-AU"], speechLocale: "en-US"),
            .installed(index: 1)
        )
    }

    func testVoiceChoiceFallsBackToFirstEnglishVoiceWhenRequestedLocaleIsMissing() {
        XCTAssertEqual(
            PronunciationSpeaker.chooseVoice(fromLanguages: ["ja-JP", "zh-TW", "en-GB", "en-AU"], speechLocale: "en-US"),
            .installed(index: 2)
        )
    }

    func testVoiceChoiceUsesSystemAmericanEnglishWhenNoEnglishVoiceIsInstalled() {
        for languages in [[], ["ja-JP", "zh-TW"]] {
            XCTAssertEqual(
                PronunciationSpeaker.chooseVoice(fromLanguages: languages, speechLocale: "en-GB"),
                .systemDefault(language: "en-US")
            )
        }
    }

    func testVoiceChoiceNeverPicksNonEnglishVoiceEvenWhenLocaleMatches() {
        XCTAssertEqual(
            PronunciationSpeaker.chooseVoice(fromLanguages: ["ja-JP", "en-GB"], speechLocale: "ja-JP"),
            .installed(index: 1)
        )
    }

    func testPronunciationUtteranceUsesNaturalTextSpeechAndRequestedInstalledLocale() {
        let pronunciation = VocabularyPronunciation(
            id: "lead-us-1",
            ipa: "liːd",
            speechLocale: "en-US",
            region: "US"
        )
        let voices = ["ja-JP", "en-GB", "en-US"].map(StubVoice.init)
        let utterance = PronunciationSpeaker.makeUtterance(
            expression: "lead",
            pronunciation: pronunciation,
            availableVoices: voices
        )

        XCTAssertEqual(utterance.speechString, "lead")
        XCTAssertIdentical(utterance.voice, voices[2])
        let key = NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute)
        XCTAssertNil(utterance.attributedSpeechString.attribute(key, at: 0, effectiveRange: nil))
    }

    func testPhraseUtteranceUsesNaturalTextSpeechInsteadOfWholePhraseIPAOverride() {
        let pronunciation = VocabularyPronunciation(
            id: "give-me-a-call-us-1",
            ipa: "ɡɪv mi ə kɔl",
            speechLocale: "en-US",
            region: "US"
        )
        let voices = [StubVoice(language: "en-US")]
        let utterance = PronunciationSpeaker.makeUtterance(
            expression: "give me a call",
            pronunciation: pronunciation,
            availableVoices: voices
        )

        XCTAssertEqual(utterance.speechString, "give me a call")
        let key = NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute)
        XCTAssertNil(utterance.attributedSpeechString.attribute(key, at: 0, effectiveRange: nil))
    }

    func testBundledSeedHasCompleteRichEntries() throws {
        let items = try SeedLoader().loadBundledSeed()

        XCTAssertGreaterThanOrEqual(items.count, 10_021)
        XCTAssertGreaterThanOrEqual(items.filter { $0.level == .basic }.count, 1_588)
        XCTAssertGreaterThanOrEqual(items.filter { $0.level == .intermediate }.count, 2_983)
        XCTAssertGreaterThanOrEqual(items.filter { $0.level == .advanced }.count, 5_450)
        for item in items {
            XCTAssertFalse(item.pronunciations.isEmpty, item.id)
            XCTAssertTrue((1...3).contains(item.senses.count), item.id)
            XCTAssertEqual(item.primarySense.id, item.primarySenseID, item.id)
            let pronunciationIDs = Set(item.pronunciations.map(\.id))
            XCTAssertTrue(item.senses.allSatisfy { sense in
                !sense.pronunciationIDs.isEmpty
                    && Set(sense.pronunciationIDs).isSubset(of: pronunciationIDs)
                    && !sense.meaning["en", default: ""].isEmpty
                    && !sense.meaning["zh-Hant", default: ""].isEmpty
                    && !sense.example.text.isEmpty
                    && !sense.example.translation["zh-Hant", default: ""].isEmpty
            }, item.id)
        }
        XCTAssertNoThrow(try SeedValidator.validate(items))
    }

    func testBundledVocabularyNoticesExist() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt"))
        XCTAssertFalse(try String(contentsOf: url, encoding: .utf8).isEmpty)
    }

    func testValidationRejectsDuplicateIDs() throws {
        let item = try XCTUnwrap(SeedLoader.sampleItems.first)

        XCTAssertThrowsError(try SeedValidator.validate([item, item])) { error in
            XCTAssertEqual(error as? SeedValidationError, .duplicateID(item.id))
        }
    }

    func testBundledSeedHasUniqueUpgradedExpressions() throws {
        let items = try SeedLoader().loadBundledSeed()
        let normalized = items.map {
            $0.upgradedExpression.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }

        XCTAssertEqual(Set(normalized).count, items.count)
    }

    func testBundledSeedKeepsQuizAndPronunciationAligned() throws {
        for item in try SeedLoader().loadBundledSeed() {
            XCTAssertEqual(item.quiz.options[item.quiz.correctOptionIndex], item.upgradedExpression, item.id)
            XCTAssertTrue(item.pronunciations.allSatisfy { $0.speechLocale.hasPrefix("en-") }, item.id)
        }
    }

    func testValidationRejectsUnknownPronunciationReference() throws {
        var item = try XCTUnwrap(SeedLoader.sampleItems.first)
        item.senses[0].pronunciationIDs = ["missing"]

        XCTAssertThrowsError(try SeedValidator.validate([item])) { error in
            XCTAssertEqual(error as? SeedValidationError, .invalidPronunciationReference(item.id))
        }
    }

    func testValidationRejectsCombinedPronunciationVariants() throws {
        var item = try XCTUnwrap(SeedLoader.sampleItems.first)
        item.pronunciations[0].ipa = "liːd~lɛd"

        XCTAssertThrowsError(try SeedValidator.validate([item]))
    }

    func testValidationRejectsInvalidCorrectOptionIndex() throws {
        var item = try XCTUnwrap(SeedLoader.sampleItems.first)
        item.quiz.correctOptionIndex = item.quiz.options.count

        XCTAssertThrowsError(try SeedValidator.validate([item])) { error in
            XCTAssertEqual(error as? SeedValidationError, .invalidCorrectOptionIndex(item.id))
        }
    }

    func testValidationRejectsMissingRequiredField() throws {
        var item = try XCTUnwrap(SeedLoader.sampleItems.first)
        item.upgradedExpression = ""

        XCTAssertThrowsError(try SeedValidator.validate([item])) { error in
            XCTAssertEqual(error as? SeedValidationError, .missingRequiredField(item.id))
        }
    }

    func testValidationRejectsOutOfOrderSortOrderWithinLevel() throws {
        var first = try XCTUnwrap(SeedLoader.sampleItems.first)
        var second = try XCTUnwrap(SeedLoader.sampleItems.dropFirst().first)
        first.level = .basic
        second.level = .basic
        first.sortOrder = 2
        second.sortOrder = 1

        XCTAssertThrowsError(try SeedValidator.validate([first, second])) { error in
            XCTAssertEqual(error as? SeedValidationError, .sortOrderNotAscending(.basic))
        }
    }
}
