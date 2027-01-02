import SwiftData
import XCTest
@testable import Vocaby

/// App 內的詞庫是建置時由 VocabularySeed.json 壓出來的:內容要與原檔相同、壞掉要明確失敗、不可動到既有進度。
final class SeedLoaderTests: XCTestCase {
    private let archiveName = "VocabularySeed.json.lzfse"
    private let checksumName = "VocabularySeed.json.sha256"
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testBundledSeedIsByteIdenticalToTheRepositorySource() throws {
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Vocaby/Resources/VocabularySeed.json")

        XCTAssertTrue(try SeedLoader().bundledSeedData() == Data(contentsOf: source))
        XCTAssertNil(
            Bundle.main.url(forResource: "VocabularySeed", withExtension: "json"),
            "App 內只放壓縮檔"
        )
    }

    func testMissingArchiveOrChecksumFailsAsMissing() throws {
        for missing in [archiveName, checksumName] {
            let bundle = try bundleCopy { try FileManager.default.removeItem(at: $0.appendingPathComponent(missing)) }

            XCTAssertThrowsError(try SeedLoader(bundle: bundle).loadBundledSeed(), missing) { error in
                XCTAssertEqual(error as? SeedLoaderError, .missingResource, missing)
            }
        }
    }

    func testTruncatedOrEmptyArchiveFailsAsCorrupted() throws {
        for length in [0, 1_000_000] {
            let bundle = try bundleCopy {
                let url = $0.appendingPathComponent(archiveName)
                try Data(contentsOf: url).prefix(length).write(to: url)
            }

            XCTAssertThrowsError(try SeedLoader(bundle: bundle).loadBundledSeed(), "\(length) bytes") { error in
                XCTAssertEqual(error as? SeedLoaderError, .corruptedResource, "\(length) bytes")
            }
        }
    }

    /// 解得開、也是合法 JSON,但內容不是原檔:包含最危險的空詞庫。
    func testReadableArchiveWithDifferentContentFailsAsCorrupted() throws {
        let bundle = try bundleCopy {
            let emptyBank = try (Data("[]".utf8) as NSData).compressed(using: .lzfse) as Data
            try emptyBank.write(to: $0.appendingPathComponent(archiveName))
        }

        XCTAssertThrowsError(try SeedLoader(bundle: bundle).loadBundledSeed()) { error in
            XCTAssertEqual(error as? SeedLoaderError, .corruptedResource)
        }
    }

    /// 舊版留下的進度存在磁碟上;換成壓縮詞庫後重開,進度原封不動、今日課程沿用,字也都還查得到。
    func testExistingProgressSurvivesLoadingTheCompressedSeed() throws {
        let storeURL = directory.appendingPathComponent("progress.store")
        let dayKey = "2026-07-10"
        let now = try XCTUnwrap(DayKeyService().date(for: dayKey)).addingTimeInterval(3_600)
        // 2.0.1 詞庫裡的 ID,寫死才守得住「ID 沒有因為換格式而改變」。
        let learnedID = "bank-basic-0001"
        let savedID = "basic-001"

        do {
            let context = ModelContext(try container(at: storeURL))
            context.insert(WordProgress(
                itemID: learnedID, level: .basic, firstSeenAt: now, correctCount: 3,
                easeFactor: 2.7, repetitionCount: 3, intervalDays: 15, updatedAt: now
            ))
            context.insert(WordProgress(itemID: savedID, level: .basic, isSaved: true, updatedAt: now))
            context.insert(QuizResult(
                dayKey: dayKey, itemID: learnedID, selectedOptionIndex: 1, correctOptionIndex: 1, answeredAt: now
            ))
            let session = DailySession(dayKey: dayKey, targetItemCount: 2, createdAt: now)
            session.items = [
                DailySessionItem(itemID: learnedID, position: 0, answeredAt: now, wasCorrect: true),
                DailySessionItem(itemID: savedID, position: 1)
            ]
            context.insert(session)
            try context.save()
        }

        let seed = try SeedLoader().loadBundledSeed()
        let context = ModelContext(try container(at: storeURL))
        let session = try XCTUnwrap(DailySessionService().sessionForToday(
            dayKey: dayKey,
            seed: seed,
            progressRows: try context.fetch(FetchDescriptor<WordProgress>()),
            preferences: .defaults,
            now: now,
            in: context
        ))
        try context.save()

        XCTAssertEqual(session.targetItemCount, 2)
        XCTAssertEqual(session.items.sorted { $0.position < $1.position }.map(\.itemID), [learnedID, savedID])
        XCTAssertEqual(session.completedItemCount, 1)

        let reopened = ModelContext(try container(at: storeURL))
        let progress = try reopened.fetch(FetchDescriptor<WordProgress>())
        let learned = try XCTUnwrap(progress.first { $0.itemID == learnedID })
        XCTAssertEqual(progress.count, 2)
        XCTAssertEqual(learned.correctCount, 3)
        XCTAssertEqual(learned.repetitionCount, 3)
        XCTAssertEqual(learned.intervalDays, 15)
        XCTAssertEqual(learned.easeFactor, 2.7)
        XCTAssertEqual(progress.first { $0.itemID == savedID }?.isSaved, true)
        XCTAssertEqual(try reopened.fetchCount(FetchDescriptor<QuizResult>()), 1)
        XCTAssertEqual(try reopened.fetchCount(FetchDescriptor<DailySession>()), 1)
        XCTAssertTrue(Set(seed.map(\.id)).isSuperset(of: [learnedID, savedID]))
    }

    private func container(at url: URL) throws -> ModelContainer {
        let schema = Schema([
            WordProgress.self, DailySession.self, DailySessionItem.self,
            QuizResult.self, PracticeAttemptRecord.self, AchievementRecord.self
        ])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
    }

    /// 複製 App 內真正的詞庫資源再動手腳,讓失敗只來自被改的那一處。
    private func bundleCopy(_ alter: (URL) throws -> Void) throws -> Bundle {
        let copy = directory.appendingPathComponent("\(UUID().uuidString).bundle")
        try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
        for name in [archiveName, checksumName] {
            let source = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: nil), name)
            try FileManager.default.copyItem(at: source, to: copy.appendingPathComponent(name))
        }
        try alter(copy)
        return try XCTUnwrap(Bundle(url: copy))
    }
}
