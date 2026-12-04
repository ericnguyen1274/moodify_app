import XCTest
@testable import MoodifyCore

// MARK: - Dữ liệu và công cụ giả cho test (chỉ dùng trong test, không phải dữ liệu giả để mô phỏng phát nhạc)
private func track(_ id: String = "t1", _ title: String = "Levitating", _ artist: String = "Dua Lipa",
                   yt: String? = nil, tags: [String] = []) -> Track {
    Track(id: id, title: title, artist: artist, youtubeID: yt, valence: 0, arousal: 0, tags: tags)
}

private func vid(_ id: String, _ title: String, _ channel: String = "Dua Lipa", embeddable: Bool = true,
                 isPublic: Bool = true, duration: Int? = 200, blocked: [String] = []) -> YouTubeVideo {
    YouTubeVideo(videoID: id, title: title, channelTitle: channel, embeddable: embeddable, isPublic: isPublic,
                 durationSeconds: duration, blockedRegions: blocked)
}

private final class MockHTTP: HTTPClient {
    var handler: (URLRequest) throws -> (Data, Int) = { _ in (Data(), 200) }
    private(set) var requests: [URLRequest] = []
    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        let (d, code) = try handler(request)
        return (d, HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
    }
}

private func proxyJSON(_ items: [String]) -> Data { Data("{\"items\":[\(items.joined(separator: ","))]}".utf8) }
private func proxyItem(_ id: String, _ title: String, channel: String = "Dua Lipa", embeddable: String = "true") -> String {
    "{\"videoID\":\"\(id)\",\"title\":\"\(title)\",\"channelTitle\":\"\(channel)\",\"embeddable\":\(embeddable),\"isPublic\":true,\"durationSeconds\":200,\"blockedRegions\":[]}"
}

private func makeService(_ http: MockHTTP,
                         transport: YouTubeAPIConfiguration.Transport = .proxy(baseURL: URL(string: "https://proxy.example")!, token: "tok"),
                         limit: Int = 60, clock: @escaping () -> Date = Date.init)
    -> (service: YouTubeSearchService, cache: YouTubeSearchCache) {
    let cache = YouTubeSearchCache(fileURL: nil, now: clock)
    var cfg = YouTubeAPIConfiguration(transport: transport)
    cfg.dailySearchLimit = limit
    let defaults = UserDefaults(suiteName: "moodify-test-\(UUID().uuidString)")!
    return (YouTubeSearchService(config: cfg, cache: cache, http: http, defaults: defaults, now: clock), cache)
}

// MARK: - Xếp hạng
final class YouTubeRankerTests: XCTestCase {
    func testOfficialAudioBeatsCoverAndRemix() {
        let vids = [vid("cov", "Levitating (Dua Lipa Cover) by Someone", "Someone"),
                    vid("rmx", "Levitating (Club Remix)", "DJ X"),
                    vid("ok", "Dua Lipa - Levitating (Official Audio)", "Dua Lipa")]
        let r = YouTubeRanker.rank(vids, for: track(), bad: [], region: "VN")
        XCTAssertEqual(r.first?.video.videoID, "ok")
        XCTAssertTrue(r.first!.reasons.contains("Tiêu đề ghi Official Audio"))
    }

    func testUnplayableVideosAreExcluded() {
        let vids = [vid("noembed", "Dua Lipa - Levitating", embeddable: false),
                    vid("private", "Dua Lipa - Levitating", isPublic: false),
                    vid("blocked", "Dua Lipa - Levitating", blocked: ["VN"]),
                    vid("good", "Dua Lipa - Levitating")]
        XCTAssertEqual(YouTubeRanker.rank(vids, for: track(), bad: [], region: "VN").map(\.video.videoID), ["good"])
    }

    func testBadVideoSinksAndIsNotAutoChosen() {
        let vids = [vid("a", "Dua Lipa - Levitating (Official Audio)"), vid("b", "Levitating - Dua Lipa")]
        let r = YouTubeRanker.rank(vids, for: track(), bad: ["a"], region: "VN")
        XCTAssertEqual(r.first?.video.videoID, "b")
        XCTAssertTrue(r.last!.isBad)
        XCTAssertEqual(SearchOutcome(ranked: r, fromCache: false).best?.video.videoID, "b")
        let onlyBad = YouTubeRanker.rank([vids[0]], for: track(), bad: ["a"], region: "VN")
        XCTAssertNil(SearchOutcome(ranked: onlyBad, fromCache: false).best)
    }

    func testWrongSongNeedsUserChoice() {
        let r = YouTubeRanker.rank([vid("x", "Dua Lipa - Physical (Official Audio)")], for: track(), bad: [], region: "VN")
        XCTAssertLessThan(r.first!.titleMatch, YouTubeRanker.minTitleMatch)
        XCTAssertNil(SearchOutcome(ranked: r, fromCache: false).best)
    }

    func testRankingEvidenceNeverClaimsOfficial() {
        let r = YouTubeRanker.rank([vid("t", "Levitating", "Dua Lipa - Topic")], for: track(), bad: [], region: "VN")
        XCTAssertTrue(r.first!.reasons.contains("Kênh Topic do YouTube tạo cho nghệ sĩ"))
        XCTAssertFalse(r.first!.reasons.contains { $0.lowercased().contains("chính thức") })
    }

    func testLiveIsAllowedWhenTheSongItselfIsLive() {
        let live = track("l", "Hello (Live)", "Adele")
        let r = YouTubeRanker.rank([vid("v", "Adele - Hello (Live)", "Adele")], for: live, bad: [], region: "VN")
        XCTAssertFalse(r.first!.reasons.contains("Có từ “live”"))
    }

    func testDuplicatesAreRemovedAndOrderIsStable() {
        let r = YouTubeRanker.rank([vid("a", "Levitating"), vid("a", "Levitating"), vid("b", "Levitating")],
                                   for: track(), bad: [], region: "VN")
        XCTAssertEqual(r.map(\.video.videoID), ["a", "b"])
    }
}

// MARK: - Cache
final class YouTubeSearchCacheTests: XCTestCase {
    func testPersistsAcrossInstances() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("yt-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let a = YouTubeSearchCache(fileURL: url)
        a.save(key: "t1", query: "q", videos: [vid("v", "Levitating")])
        a.rememberChosen("v", for: "t1"); a.markBad("zzz")
        let b = YouTubeSearchCache(fileURL: url)
        XCTAssertEqual(b.entry(for: "t1")?.videos.first?.videoID, "v")
        XCTAssertEqual(b.chosenVideoID(for: "t1"), "v")
        XCTAssertTrue(b.isBad("zzz"))
    }

    func testEntryAndBadMarksExpire() {
        var t = Date(timeIntervalSince1970: 1_000_000)
        let c = YouTubeSearchCache(fileURL: nil, ttl: 100, badTTL: 200, noResultsTTL: 50, now: { t })
        c.save(key: "k", query: "q", videos: [vid("v", "x")]); c.markBad("b"); c.markNoResults("k")
        t = t.addingTimeInterval(60)
        XCTAssertNotNil(c.entry(for: "k")); XCTAssertTrue(c.isBad("b")); XCTAssertFalse(c.hasRecentNoResults("k"))
        t = t.addingTimeInterval(60)
        XCTAssertNil(c.entry(for: "k")); XCTAssertNotNil(c.entry(for: "k", allowStale: true)); XCTAssertTrue(c.isBad("b"))
        t = t.addingTimeInterval(100)
        XCTAssertFalse(c.isBad("b")); XCTAssertTrue(c.badIDs.isEmpty)
    }

    func testChosenCanBeClearedAndSavingResultsClearsNegativeCache() {
        let c = YouTubeSearchCache(fileURL: nil)
        c.rememberChosen("v", for: "k"); c.clearChosen(for: "k")
        XCTAssertNil(c.chosenVideoID(for: "k"))
        c.markNoResults("k"); XCTAssertTrue(c.hasRecentNoResults("k"))
        c.save(key: "k", query: "q", videos: []); XCTAssertFalse(c.hasRecentNoResults("k"))
    }
}

// MARK: - Dịch vụ tìm kiếm
final class YouTubeSearchServiceTests: XCTestCase {
    func testFreeTextSearchUsesProxyAndCachesNormalizedQuery() async throws {
        let http = MockHTTP()
        http.handler = { _ in (proxyJSON([proxyItem("abcdefghijk", "Sơn Tùng - Hãy trao cho anh")]), 200) }
        let (service, _) = makeService(http)

        let first = try await service.search(query: "  Sơn   Tùng ")
        let second = try await service.search(query: "son tung")

        XCTAssertEqual(first.map(\.videoID), ["abcdefghijk"])
        XCTAssertEqual(second.map(\.videoID), ["abcdefghijk"])
        XCTAssertEqual(http.requests.count, 1)
        let components = URLComponents(url: http.requests[0].url!, resolvingAgainstBaseURL: false)!
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "q" })?.value, "Sơn Tùng")
    }

    func testFreeTextSearchRejectsInvalidQueryWithoutNetwork() async {
        let http = MockHTTP()
        let (service, _) = makeService(http)

        do {
            _ = try await service.search(query: " ")
            XCTFail("Expected invalid query")
        } catch {
            XCTAssertEqual(error as? YouTubeSearchError, .invalidQuery)
        }
        XCTAssertTrue(http.requests.isEmpty)
    }

    func testSearchesViaProxyAndChoosesBest() async throws {
        let http = MockHTTP()
        http.handler = { _ in (proxyJSON([proxyItem("cov", "Levitating cover", channel: "X"),
                                          proxyItem("ok", "Dua Lipa - Levitating (Official Audio)")]), 200) }
        let (s, _) = makeService(http)
        let out = try await s.resolve(for: track())
        XCTAssertEqual(out.best?.video.videoID, "ok")
        XCTAssertFalse(out.fromCache)
        XCTAssertEqual(http.requests.count, 1)
        let url = http.requests[0].url!.absoluteString
        XCTAssertTrue(url.hasPrefix("https://proxy.example/search"))
        XCTAssertTrue(url.contains("Official%20Audio") || url.contains("Official+Audio"))
        XCTAssertEqual(http.requests[0].value(forHTTPHeaderField: "x-moodify-token"), "tok")
    }

    func testReopeningATrackUsesCacheAndNeverCallsApiAgain() async throws {
        let http = MockHTTP()
        http.handler = { _ in (proxyJSON([proxyItem("ok", "Dua Lipa - Levitating")]), 200) }
        let (s, _) = makeService(http)
        _ = try await s.resolve(for: track())
        let again = try await s.resolve(for: track())
        XCTAssertTrue(again.fromCache)
        XCTAssertEqual(http.requests.count, 1)
    }

    func testCatalogIdIsPreferredWithoutNetwork() async throws {
        let http = MockHTTP()
        let (s, _) = makeService(http)
        let out = try await s.resolve(for: track(yt: "CAT12345678"))
        XCTAssertEqual(out.best?.video.videoID, "CAT12345678")
        XCTAssertEqual(http.requests.count, 0)
    }

    func testBadCatalogIdFallsBackToSearch() async throws {
        let http = MockHTTP()
        http.handler = { _ in (proxyJSON([proxyItem("new", "Dua Lipa - Levitating")]), 200) }
        let (s, cache) = makeService(http)
        cache.markBad("CAT12345678")
        let out = try await s.resolve(for: track(yt: "CAT12345678"))
        XCTAssertEqual(out.best?.video.videoID, "new")
    }

    func testUserChoiceWinsOverCatalogAndSearch() async throws {
        let http = MockHTTP()
        let (s, cache) = makeService(http)
        cache.rememberChosen("MINE1234567", for: "t1")
        let out = try await s.resolve(for: track(yt: "CAT12345678"))
        XCTAssertEqual(out.best?.video.videoID, "MINE1234567")
        XCTAssertEqual(http.requests.count, 0)
    }

    func testQuotaExceededFromServerBlocksFurtherCalls() async {
        let http = MockHTTP()
        http.handler = { _ in (Data("{\"error\":\"quotaExceeded\"}".utf8), 429) }
        let (s, _) = makeService(http)
        do { _ = try await s.resolve(for: track("a")); XCTFail() } catch { XCTAssertEqual(error as? YouTubeSearchError, .quotaExceeded) }
        do { _ = try await s.resolve(for: track("b", "Physical")); XCTFail() } catch { XCTAssertEqual(error as? YouTubeSearchError, .quotaExceeded) }
        XCTAssertEqual(http.requests.count, 1, "Sau khi báo hết hạn mức, không được gọi mạng nữa")
    }

    func testQuotaExceededIsDetectedInDirectModeOn403() async {
        let http = MockHTTP()
        http.handler = { _ in (Data("{\"error\":{\"errors\":[{\"reason\":\"quotaExceeded\"}]}}".utf8), 403) }
        let (s, _) = makeService(http, transport: .direct(apiKey: "k"))
        do { _ = try await s.resolve(for: track()); XCTFail() } catch { XCTAssertEqual(error as? YouTubeSearchError, .quotaExceeded) }
    }

    func testDailyLimitStopsCallsLocally() async {
        let http = MockHTTP()
        http.handler = { _ in (proxyJSON([proxyItem("v", "Song")]), 200) }
        let (s, _) = makeService(http, limit: 2)
        _ = try? await s.resolve(for: track("a", "Song One", "A"))
        _ = try? await s.resolve(for: track("b", "Song Two", "B"))
        do { _ = try await s.resolve(for: track("c", "Song Three", "C")); XCTFail() } catch { XCTAssertEqual(error as? YouTubeSearchError, .quotaExceeded) }
        XCTAssertEqual(http.requests.count, 2)
    }

    func testOfflineInvalidJsonAndServerErrors() async {
        let http = MockHTTP()
        let (s, _) = makeService(http)
        http.handler = { _ in throw URLError(.notConnectedToInternet) }
        do { _ = try await s.resolve(for: track("a")); XCTFail() } catch { XCTAssertEqual(error as? YouTubeSearchError, .offline) }
        http.handler = { _ in (Data("không phải json".utf8), 200) }
        do { _ = try await s.resolve(for: track("b", "Other", "Y")); XCTFail() } catch { XCTAssertEqual(error as? YouTubeSearchError, .invalidResponse) }
        http.handler = { _ in (Data(), 500) }
        do { _ = try await s.resolve(for: track("c", "Third", "Z")); XCTFail() } catch { XCTAssertEqual(error as? YouTubeSearchError, .http(500)) }
    }

    func testNoResultsIsCachedNegatively() async {
        let http = MockHTTP()
        http.handler = { _ in (proxyJSON([]), 200) }
        let (s, _) = makeService(http)
        do { _ = try await s.resolve(for: track()); XCTFail() } catch { XCTAssertEqual(error as? YouTubeSearchError, .noResults) }
        do { _ = try await s.resolve(for: track()); XCTFail() } catch { XCTAssertEqual(error as? YouTubeSearchError, .noResults) }
        XCTAssertEqual(http.requests.count, 1)
    }

    func testNonEmbeddableOrMissingEmbedInfoIsNeverAssumedPlayable() async {
        let http = MockHTTP()
        http.handler = { _ in (proxyJSON([proxyItem("a", "Dua Lipa - Levitating", embeddable: "false"),
                                          "{\"videoID\":\"b\",\"title\":\"Dua Lipa - Levitating\",\"channelTitle\":\"Dua Lipa\"}"]), 200) }
        let (s, _) = makeService(http)
        do { _ = try await s.resolve(for: track()); XCTFail() } catch { XCTAssertEqual(error as? YouTubeSearchError, .noResults) }
    }

    func testNotConfigured() async {
        let (s, _) = makeService(MockHTTP(), transport: .unconfigured)
        XCTAssertFalse(s.isConfigured)
        do { _ = try await s.resolve(for: track()); XCTFail() } catch { XCTAssertEqual(error as? YouTubeSearchError, .notConfigured) }
    }

    func testForceRefreshCallsNetworkAgain() async throws {
        let http = MockHTTP()
        http.handler = { _ in (proxyJSON([proxyItem("ok", "Dua Lipa - Levitating")]), 200) }
        let (s, _) = makeService(http)
        _ = try await s.search(track: track())
        _ = try await s.search(track: track())
        XCTAssertEqual(http.requests.count, 1)
        _ = try await s.search(track: track(), forceRefresh: true)
        XCTAssertEqual(http.requests.count, 2)
    }

    func testDirectModeParsesSearchAndVideoDetails() async throws {
        let http = MockHTTP()
        http.handler = { req in
            let path = req.url!.path
            if path.hasSuffix("/search") {
                return (Data("{\"items\":[{\"id\":{\"videoId\":\"v1\"}},{\"id\":{\"videoId\":\"v2\"}}]}".utf8), 200)
            }
            let body = """
            {"items":[
             {"id":"v1","snippet":{"title":"Dua Lipa - Levitating (Official Audio)","channelTitle":"Dua Lipa","publishedAt":"2020-03-01T00:00:00Z"},
              "contentDetails":{"duration":"PT3M23S"},"status":{"embeddable":true,"privacyStatus":"public"}},
             {"id":"v2","snippet":{"title":"Dua Lipa - Levitating","channelTitle":"Dua Lipa"},
              "contentDetails":{"duration":"PT3M23S"},"status":{"embeddable":false,"privacyStatus":"public"}}]}
            """
            return (Data(body.utf8), 200)
        }
        let (s, _) = makeService(http, transport: .direct(apiKey: "KEY"))
        let ranked = try await s.search(track: track())
        XCTAssertEqual(ranked.map(\.video.videoID), ["v1"])
        XCTAssertEqual(ranked.first?.video.durationSeconds, 203)
        XCTAssertEqual(http.requests.count, 2)
        XCTAssertTrue(http.requests[0].url!.absoluteString.contains("videoEmbeddable=true"))
    }

    func testParseDurationAndProblemMapping() {
        XCTAssertEqual(YouTubeSearchService.parseDuration("PT1H2M3S"), 3723)
        XCTAssertEqual(YouTubeSearchService.parseDuration("PT45S"), 45)
        XCTAssertNil(YouTubeSearchService.parseDuration("khong hop le"))
        XCTAssertEqual(PlaybackProblem.fromPlayer(code: 150).kind, .embeddingDisabled)
        XCTAssertEqual(PlaybackProblem.fromPlayer(code: 100).kind, .privateOrDeleted)
        XCTAssertEqual(PlaybackProblem.fromPlayer(code: 153).kind, .playerConfiguration)
        XCTAssertFalse(PlaybackProblem.fromPlayer(code: 152).blamesVideo)
        XCTAssertTrue(PlaybackProblem.fromPlayer(code: 101).blamesVideo)
        XCTAssertEqual(PlaybackProblem.from(.offline).kind, .network)
        XCTAssertEqual(PlaybackProblem.from(.quotaExceeded).kind, .quotaExceeded)
    }

    func testUserSwitchingVideoIsRememberedForNextTime() async throws {
        let http = MockHTTP()
        http.handler = { _ in (proxyJSON([proxyItem("a", "Dua Lipa - Levitating"), proxyItem("b", "Levitating - Dua Lipa")]), 200) }
        let (s, cache) = makeService(http)
        _ = try await s.resolve(for: track())
        cache.rememberChosen("b", for: "t1")     // người dùng chọn video khác
        let next = try await s.resolve(for: track())
        XCTAssertEqual(next.best?.video.videoID, "b")
        XCTAssertEqual(http.requests.count, 1)
    }
}
