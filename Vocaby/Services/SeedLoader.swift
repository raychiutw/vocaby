import CryptoKit
import Foundation

enum SeedLoaderError: Error, Equatable {
    case missingResource
    case corruptedResource
}

enum SeedValidationError: Error, Equatable {
    case duplicateID(String)
    case missingRequiredField(String)
    case invalidPrimarySense(String)
    case invalidPronunciationReference(String)
    case invalidCorrectOptionIndex(String)
    case sortOrderNotAscending(VocabularyLevel)
}

struct SeedLoader {
    private let bundle: Bundle

    init(bundle: Bundle = Bundle(for: BundleToken.self)) {
        self.bundle = bundle
    }

    /// App 內只有建置時產生的 LZFSE 壓縮檔與原檔的 SHA-256(見 tools/compress_vocabulary_seed.sh)。
    /// 缺檔、解不開或內容對不上都丟錯,由畫面顯示載入失敗,不會變成空詞庫。
    func loadBundledSeed() throws -> [VocabularySeedItem] {
        let items = try JSONDecoder().decode([VocabularySeedItem].self, from: bundledSeedData())
        try SeedValidator.validate(items)
        return items
    }

    /// 解壓並驗證過的詞庫 JSON,與 repo 的 VocabularySeed.json 逐位元相同。
    func bundledSeedData() throws -> Data {
        guard let archiveURL = bundle.url(forResource: "VocabularySeed.json", withExtension: "lzfse"),
              let checksumURL = bundle.url(forResource: "VocabularySeed.json", withExtension: "sha256") else {
            throw SeedLoaderError.missingResource
        }

        let archive = try Data(contentsOf: archiveURL, options: .mappedIfSafe)
        let expectedChecksum = try String(contentsOf: checksumURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let data = try? (archive as NSData).decompressed(using: .lzfse) as Data,
              // LZFSE 沒有校驗碼:少數損壞解得開、也還是合法 JSON,要靠雜湊才抓得到。
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == expectedChecksum else {
            throw SeedLoaderError.corruptedResource
        }
        return data
    }

    static let sampleItems: [VocabularySeedItem] = [
        VocabularySeedItem(
            id: "sample-basic-001",
            level: .basic,
            sortOrder: 1,
            contentLanguageCode: "en",
            supportLanguageCodes: ["zh-Hant"],
            plainExpression: "very good",
            upgradedExpression: "excellent",
            primarySenseID: "sample-basic-001-sense-1",
            pronunciations: [
                VocabularyPronunciation(
                    id: "sample-basic-001-pronunciation-1",
                    ipa: "ˈɛksələnt",
                    speechLocale: "en-US",
                    region: "US"
                )
            ],
            senses: [
                VocabularySense(
                    id: "sample-basic-001-sense-1",
                    partOfSpeech: .adjective,
                    meaning: [
                        "en": "A stronger, cleaner way to say very good.",
                        "zh-Hant": "比 very good 更精準，用來稱讚表現或品質。"
                    ],
                    example: VocabularyExample(
                        text: "Your summary was excellent.",
                        translation: ["zh-Hant": "你的摘要寫得很出色。"]
                    ),
                    pronunciationIDs: ["sample-basic-001-pronunciation-1"]
                )
            ],
            quiz: VocabularyQuiz(
                prompt: [
                    "en": "Which expression best upgrades very good?",
                    "zh-Hant": "哪個表達最適合替換 very good？"
                ],
                options: ["excellent", "very okay", "not bad", "maybe good"],
                correctOptionIndex: 0
            )
        ),
        VocabularySeedItem(
            id: "sample-basic-002",
            level: .basic,
            sortOrder: 2,
            contentLanguageCode: "en",
            supportLanguageCodes: ["zh-Hant"],
            plainExpression: "help me",
            upgradedExpression: "give me a hand",
            primarySenseID: "sample-basic-002-sense-1",
            pronunciations: [
                VocabularyPronunciation(
                    id: "sample-basic-002-pronunciation-1",
                    ipa: "ɡɪv mi ə hænd",
                    speechLocale: "en-US",
                    region: "US"
                )
            ],
            senses: [
                VocabularySense(
                    id: "sample-basic-002-sense-1",
                    partOfSpeech: .phrase,
                    meaning: [
                        "en": "A friendly request for help.",
                        "zh-Hant": "自然、口語的請人幫忙說法。"
                    ],
                    example: VocabularyExample(
                        text: "Could you give me a hand with this?",
                        translation: ["zh-Hant": "你可以幫我處理這個嗎？"]
                    ),
                    pronunciationIDs: ["sample-basic-002-pronunciation-1"]
                )
            ],
            quiz: VocabularyQuiz(
                prompt: [
                    "en": "Which expression best upgrades help me?",
                    "zh-Hant": "哪個表達最適合替換 help me？"
                ],
                options: ["give me a hand", "hand me a give", "helping maybe", "good help"],
                correctOptionIndex: 0
            )
        )
    ]
}

enum SeedValidator {
    static func validate(_ items: [VocabularySeedItem]) throws {
        var seenIDs = Set<String>()
        var lastSortOrderByLevel: [VocabularyLevel: Int] = [:]

        for item in items {
            guard seenIDs.insert(item.id).inserted else {
                throw SeedValidationError.duplicateID(item.id)
            }

            try validateRequiredFields(item)

            guard item.quiz.options.indices.contains(item.quiz.correctOptionIndex) else {
                throw SeedValidationError.invalidCorrectOptionIndex(item.id)
            }

            if let previousSortOrder = lastSortOrderByLevel[item.level],
               item.sortOrder <= previousSortOrder {
                throw SeedValidationError.sortOrderNotAscending(item.level)
            }
            lastSortOrderByLevel[item.level] = item.sortOrder
        }
    }

    private static func validateRequiredFields(_ item: VocabularySeedItem) throws {
        let requiredValues = [
            item.id,
            item.contentLanguageCode,
            item.plainExpression,
            item.upgradedExpression,
            item.primarySenseID
        ]

        if requiredValues.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            throw SeedValidationError.missingRequiredField(item.id)
        }

        if item.supportLanguageCodes.isEmpty ||
            item.supportLanguageCodes.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ||
            item.quiz.options.count < 2 ||
            item.quiz.options.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            throw SeedValidationError.missingRequiredField(item.id)
        }

        let pronunciationIDs = item.pronunciations.map(\.id)
        guard !pronunciationIDs.isEmpty,
              Set(pronunciationIDs).count == pronunciationIDs.count,
              item.pronunciations.allSatisfy({ pronunciation in
                  !pronunciation.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      !pronunciation.ipa.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      pronunciation.ipa.rangeOfCharacter(
                          from: CharacterSet(charactersIn: "/[]~")
                      ) == nil &&
                      pronunciation.speechLocale.hasPrefix("en-")
              }) else {
            throw SeedValidationError.missingRequiredField(item.id)
        }

        let senseIDs = item.senses.map(\.id)
        guard (1...3).contains(senseIDs.count),
              Set(senseIDs).count == senseIDs.count else {
            throw SeedValidationError.missingRequiredField(item.id)
        }
        guard senseIDs.contains(item.primarySenseID) else {
            throw SeedValidationError.invalidPrimarySense(item.id)
        }

        let knownPronunciationIDs = Set(pronunciationIDs)
        for sense in item.senses {
            let references = Set(sense.pronunciationIDs)
            guard !references.isEmpty,
                  references.count == sense.pronunciationIDs.count,
                  references.isSubset(of: knownPronunciationIDs) else {
                throw SeedValidationError.invalidPronunciationReference(item.id)
            }

            guard !sense.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  sense.meaning["en"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
                  !sense.example.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw SeedValidationError.missingRequiredField(item.id)
            }

            for languageCode in item.supportLanguageCodes {
                guard sense.meaning[languageCode]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
                      sense.example.translation[languageCode]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                    throw SeedValidationError.missingRequiredField(item.id)
                }
            }
        }

        for languageCode in item.supportLanguageCodes {
            guard item.quiz.prompt[languageCode]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                throw SeedValidationError.missingRequiredField(item.id)
            }
        }
    }
}

private final class BundleToken {}
