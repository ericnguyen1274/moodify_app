import XCTest
@testable import MoodifyCore

final class RecommenderTests: XCTestCase {
    private func makeCatalog() -> Catalog {
        var tracks: [Track] = []
        for v in stride(from: -1.0, through: 1.0, by: 0.25) {
            for a in stride(from: -1.0, through: 1.0, by: 0.25) {
                tracks.append(Track(id: "\(v)_\(a)", title: "t", artist: "x", youtubeID: nil, valence: v, arousal: a))
            }
        }
        return Catalog(tracks: tracks)
    }

    func testNoDuplicatesAndRequestedCount() {
        let r = Recommender(catalog: makeCatalog())
        let list = r.plan(from: VA(-0.5, 0.4), goal: .sleep, count: 8)
        XCTAssertEqual(list.count, 8)
        XCTAssertEqual(Set(list.map(\.id)).count, 8)
    }

    func testSleepGoalEndsLowArousal() {
        let r = Recommender(catalog: makeCatalog())
        let list = r.plan(from: VA(0, 0.8), goal: .sleep, count: 8)
        XCTAssertLessThan(list.last!.arousal, -0.5)
        XCTAssertGreaterThan(list.first!.arousal, list.last!.arousal)
    }

    func testExcludingIsRespected() {
        let r = Recommender(catalog: makeCatalog())
        let first = r.plan(from: VA(0, 0), goal: .accompany, count: 5)
        let second = r.plan(from: VA(0, 0), goal: .accompany, count: 5, excluding: Set(first.map(\.id)))
        XCTAssertTrue(Set(first.map(\.id)).isDisjoint(with: second.map(\.id)))
    }

    func testBackupRoundTripAndWrongPassword() throws {
        let p = BackupPayload(sessions: [], liked: ["a", "b"])
        let file = try BackupService.seal(p, password: "mat-khau-dung")
        XCTAssertEqual(try BackupService.open(file, password: "mat-khau-dung").liked.sorted(), ["a", "b"])
        XCTAssertThrowsError(try BackupService.open(file, password: "sai"))
    }

    func testCrisisDetectorIgnoresSlowly() {
        XCTAssertFalse(CrisisDetector().needsSupport("đi từ từ thôi"))
        XCTAssertTrue(CrisisDetector().needsSupport("mình không muốn sống nữa"))
    }
}

final class CatalogCSVTests: XCTestCase {
    func testParsesQuotedFieldsAndEmptyYouTubeID() {
        let csv = "id,title,artist,youtubeID,valence,arousal\n" +
                  "a1,\"Xin chào, bạn\",Ai đó,,0.5,-0.2\n" +
                  "a2,Bài hai,Ai khác,abc123,-0.3,0.4\n"
        let tracks = Catalog.parse(csv: csv)
        XCTAssertEqual(tracks.count, 2)
        XCTAssertEqual(tracks[0].title, "Xin chào, bạn")
        XCTAssertNil(tracks[0].youtubeID)
        XCTAssertEqual(tracks[1].youtubeID, "abc123")
    }
}

final class TrieSearchTests: XCTestCase {
    private func index() -> TrackIndex {
        TrackIndex([
            Track(id: "1", title: "Nắng ấm xa dần", artist: "Sơn Tùng M-TP", youtubeID: nil, valence: 0, arousal: 0, tags: ["vpop"]),
            Track(id: "2", title: "Chạy ngay đi", artist: "Sơn Tùng M-TP", youtubeID: nil, valence: 0, arousal: 0, tags: ["vpop"]),
            Track(id: "3", title: "Clair de Lune", artist: "Debussy", youtubeID: nil, valence: 0, arousal: 0, tags: ["piano"]),
        ])
    }

    func testFoldsAccentsAndD() {
        XCTAssertEqual(SearchText.fold("Đưa nhau đi trốn"), "dua nhau di tron")
    }
    func testPrefixWithoutAccents() { XCTAssertEqual(index().search("son tu").count, 2) }
    func testIntersectionOfWords() { XCTAssertEqual(index().search("son chay").map(\.id), ["2"]) }
    func testSearchByTag() { XCTAssertEqual(index().search("piano").map(\.id), ["3"]) }
    func testNoMatchAndEmptyQuery() {
        XCTAssertTrue(index().search("zzz").isEmpty)
        XCTAssertTrue(index().search("   ").isEmpty)
    }
    func testCompletionsKeepAccents() { XCTAssertTrue(index().completions(for: "so").contains("sơn")) }
    func testNoCompletionsAfterSpace() { XCTAssertTrue(index().completions(for: "son ").isEmpty) }

    func testYouTubeVideoTrieSearchesTitlesAndChannels() {
        let videos = [
            YouTubeVideo(videoID: "abcdefghijk", title: "Nắng ấm xa dần", channelTitle: "Sơn Tùng M-TP"),
            YouTubeVideo(videoID: "abcdefghijl", title: "Chạy ngay đi", channelTitle: "Sơn Tùng M-TP"),
            YouTubeVideo(videoID: "abcdefghijm", title: "Clair de Lune", channelTitle: "Debussy"),
        ]
        let videoIndex = YouTubeVideoIndex(videos)
        XCTAssertEqual(Set(videoIndex.search("son tu").map(\.videoID)), Set(["abcdefghijk", "abcdefghijl"]))
        XCTAssertEqual(videoIndex.search("son chay").map(\.videoID), ["abcdefghijl"])
        XCTAssertTrue(videoIndex.completions(for: "na").contains("nắng"))
    }

    func testCatalogReadsTagsAndYear() {
        let csv = "id,title,artist,youtubeID,valence,arousal,tags,year\n" +
                  "a,Bài A,Ai đó,,0.1,0.2,vpop;new,2024\n"
        let t = Catalog.parse(csv: csv)
        XCTAssertEqual(t.first?.tags, ["vpop", "new"])
        XCTAssertEqual(t.first?.year, 2024)
    }
}

final class YouTubeMoodQueryTests: XCTestCase {
    func testLowMoodMapsToSoothingMusicSearch() {
        let query = YouTubeMoodQuery.make(for: VA(-0.7, -0.3), goal: .accompany)
        XCTAssertTrue(query.contains("soothing"))
        XCTAssertTrue(query.contains("lofi"))
    }

    func testHighPositiveMoodMapsToUpliftingSearch() {
        let query = YouTubeMoodQuery.make(for: VA(0.7, 0.6), goal: .accompany)
        XCTAssertTrue(query.contains("uplifting"))
        XCTAssertTrue(query.contains("pop"))
    }

    func testGoalCanOverrideMoodSearchStyle() {
        XCTAssertTrue(YouTubeMoodQuery.make(for: VA(-0.7, 0.6), goal: .sleep).contains("sleep"))
        XCTAssertTrue(YouTubeMoodQuery.make(for: VA(-0.7, -0.6), goal: .energize).contains("energetic"))
    }
}

final class VoiceEmotionClassifierTests: XCTestCase {
    func testSadPredictionMapsToLowValenceAndArousal() throws {
        let probabilities = [0.02, 0.01, 0.03, 0.04, 0.1, 0.02, 0.72, 0.04, 0.02]
        let result = try XCTUnwrap(VoiceEmotionClassifier.classify(probabilities: probabilities))

        XCTAssertEqual(result.emotion, .sad)
        XCTAssertEqual(result.confidence, 0.72, accuracy: 0.001)
        XCTAssertEqual(result.va, VA(-0.7, -0.45))
    }

    func testHappyPredictionMapsToPositiveMood() throws {
        let result = try XCTUnwrap(VoiceEmotionClassifier.classify(
            probabilities: [0.01, 0.01, 0.02, 0.82, 0.08, 0.01, 0.02, 0.02, 0.01]
        ))

        XCTAssertEqual(result.emotion, .happy)
        XCTAssertEqual(result.va, VA(0.7, 0.55))
    }

    func testUnclassifiedAndMalformedPredictionsDoNotInventMood() throws {
        let other = try XCTUnwrap(VoiceEmotionClassifier.classify(
            probabilities: [0, 0, 0, 0, 0, 0.8, 0, 0, 0.2]
        ))

        XCTAssertEqual(other.emotion, .other)
        XCTAssertNil(other.va)
        XCTAssertNil(VoiceEmotionClassifier.classify(probabilities: [0.5, .nan]))
        XCTAssertNil(VoiceEmotionClassifier.classify(probabilities: Array(repeating: 0, count: 9)))
    }
}

final class SuggesterTests: XCTestCase {
    private func catalog() -> Catalog {
        Catalog(tracks: [
            Track(id: "a", title: "A", artist: "X", youtubeID: nil, valence: 0.2, arousal: -0.8, tags: ["piano"]),
            Track(id: "b", title: "B", artist: "X", youtubeID: nil, valence: 0.3, arousal: -0.7, tags: ["piano"]),
            Track(id: "c", title: "C", artist: "X", youtubeID: nil, valence: 0.25, arousal: -0.75, tags: ["piano"]),
            Track(id: "d", title: "D", artist: "Y", youtubeID: nil, valence: 0.9, arousal: 0.9, tags: ["rap"]),
            Track(id: "e", title: "E", artist: "Z", youtubeID: nil, valence: 0.1, arousal: -0.6, tags: ["chill"]),
        ])
    }

    func testClosestToTargetComesFirst() {
        let out = Suggester(catalog: catalog()).tracks(near: VA(0.25, -0.75), profile: .empty, limit: 3, maxPerArtist: 5)
        XCTAssertEqual(out.first?.id, "c")
        XCTAssertFalse(out.contains { $0.id == "d" })
    }

    func testMaxPerArtistIsRespected() {
        let out = Suggester(catalog: catalog()).tracks(near: VA(0.25, -0.75), profile: .empty, limit: 5, maxPerArtist: 2)
        XCTAssertLessThanOrEqual(out.filter { $0.artist == "X" }.count, 2)
    }

    func testSkippedTrackIsPushedDown() {
        var p = TasteProfile.empty
        p.skipped = ["c"]
        let out = Suggester(catalog: catalog()).tracks(near: VA(0.25, -0.75), profile: p, limit: 3, maxPerArtist: 5)
        XCTAssertNotEqual(out.first?.id, "c")
    }

    func testExcludingAndSeed() {
        let cat = catalog()
        let seed = cat.track("a")
        let out = Suggester(catalog: cat).tracks(near: seed!.va, profile: .empty, seed: seed, limit: 5,
                                                 excluding: ["b"], maxPerArtist: 5)
        XCTAssertFalse(out.contains { $0.id == "a" || $0.id == "b" })
    }

    func testTasteProfileCenterAndTags() {
        let p = TasteProfile.build(catalog: catalog(), liked: ["a", "b", "c"], skipped: [], recent: [])
        XCTAssertTrue(p.hasTaste)
        XCTAssertEqual(p.tagAffinity["piano"], 1.0)
        XCTAssertEqual(p.center?.arousal ?? 0, -0.75, accuracy: 0.01)
    }

    func testNightIsCalmerThanAfternoon() {
        XCTAssertLessThan(TimeOfDay.prior(hour: 23).arousal, TimeOfDay.prior(hour: 15).arousal)
        XCTAssertEqual(TimeOfDay.label(hour: 2), "đêm khuya")
    }
}

final class VietnameseFoldTests: XCTestCase {
    func testAllVietnameseMarksAreRemoved() {
        XCTAssertEqual(SearchText.fold("ăâêôơư ắằẳẵặ ấầẩẫậ ếềểễệ ốồổỗộ ớờởỡợ ứừửữự ýỳỷỹỵ đĐ"),
                       "aaeoou aaaaa aaaaa eeeee ooooo ooooo uuuuu yyyyy dd")
    }

    func testDecomposedTitleStillMatchesPlainQuery() {
        let title = "Nắng ấm xa dần".decomposedStringWithCanonicalMapping
        let artist = "Sơn Tùng M-TP".decomposedStringWithCanonicalMapping
        let index = TrackIndex([Track(id: "1", title: title, artist: artist, youtubeID: nil, valence: 0, arousal: 0)])
        XCTAssertEqual(index.search("nang am").count, 1)
        XCTAssertEqual(index.search("son tung").count, 1)
        XCTAssertEqual(index.search("Sơn Tùng").count, 1)     // gõ có dấu cũng khớp
        XCTAssertEqual(index.count, 1)
    }
}
