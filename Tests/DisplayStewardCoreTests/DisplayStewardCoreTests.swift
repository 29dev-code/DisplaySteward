import XCTest
@testable import DisplayStewardCore

final class ModeCatalogTests: XCTestCase {
    private func mode(
        _ id: Int32,
        _ width: Int,
        _ height: Int,
        pixel: (Int, Int)? = nil,
        refresh: Double = 60
    ) -> DisplayModeInfo {
        DisplayModeInfo(
            id: id,
            width: width,
            height: height,
            pixelWidth: pixel?.0 ?? width,
            pixelHeight: pixel?.1 ?? height,
            refreshRate: refresh
        )
    }

    private var sampleModes: [DisplayModeInfo] {
        [
            mode(1, 1920, 1080, pixel: (3840, 2160), refresh: 60),
            mode(2, 1920, 1080, pixel: (3840, 2160), refresh: 30),
            mode(3, 1920, 1080, pixel: (3840, 2160), refresh: 50),
            mode(4, 1920, 1080, refresh: 60),
            mode(5, 3840, 2160, refresh: 60),
            mode(6, 2240, 1260, pixel: (4480, 2520), refresh: 60),
            mode(7, 2240, 1260, refresh: 60),
            mode(8, 2560, 1440, pixel: (5120, 2880), refresh: 60),
            mode(9, 2560, 1440, pixel: (5120, 2880), refresh: 30),
        ]
    }

    func testDeduplicatedRemovesSameRoundedRefresh() {
        let modes = [
            mode(1, 1920, 1080, pixel: (3840, 2160), refresh: 59.94),
            mode(2, 1920, 1080, pixel: (3840, 2160), refresh: 60.0),
            mode(3, 1920, 1080, pixel: (3840, 2160), refresh: 50.0),
        ]
        let unique = ModeCatalog.deduplicated(modes)
        XCTAssertEqual(unique.map(\.id), [1, 3])
    }

    func testCuratedGroupsPreferHiDPIAndHideLowRefreshRates() {
        let groups = ModeCatalog.curatedGroups(sampleModes)

        // 1920×1080 group uses the HiDPI variant and hides 30 Hz.
        let fullHD = groups.first { $0.width == 1920 && $0.height == 1080 }
        XCTAssertNotNil(fullHD)
        XCTAssertEqual(fullHD?.pixelWidth, 3840)
        XCTAssertEqual(fullHD?.pixelHeight, 2160)
        XCTAssertEqual(fullHD?.modes.map(\.id), [1, 3])
        XCTAssertTrue(fullHD?.isHiDPI == true)

        // The native 3840×2160 mode stays as its own group.
        XCTAssertTrue(groups.contains { $0.width == 3840 && $0.height == 2160 && !$0.isHiDPI })

        // The low-density 2240×1260 duplicate is dropped in favor of the HiDPI one.
        let imac = groups.first { $0.width == 2240 && $0.height == 1260 }
        XCTAssertEqual(imac?.pixelWidth, 4480)
        XCTAssertEqual(imac?.modes.map(\.id), [6])

        // 2560×1440 HiDPI keeps 60 Hz only (the highest rate), dropping 30 Hz.
        let qhd = groups.first { $0.width == 2560 && $0.height == 1440 }
        XCTAssertEqual(qhd?.modes.map(\.id), [8])

        // Groups are sorted by physical pixel area descending, then width descending.
        let areas = groups.map { $0.pixelWidth * $0.pixelHeight }
        XCTAssertEqual(areas, areas.sorted(by: >))
        // 3840×2160 (area 8.29M) comes before 1920×1080 HiDPI (same area, narrower logical width).
        let native4KIndex = groups.firstIndex { $0.width == 3840 && $0.height == 2160 }
        let hidpiFullHDIndex = groups.firstIndex { $0.width == 1920 && $0.height == 1080 }
        XCTAssertNotNil(native4KIndex)
        XCTAssertNotNil(hidpiFullHDIndex)
        XCTAssertLessThan(native4KIndex!, hidpiFullHDIndex!)
    }

    func testSelectDefaultsToHighestDensity() {
        let modes = sampleModes
        XCTAssertEqual(ModeCatalog.select(from: modes, width: 1920, height: 1080, refreshRate: nil)?.id, 1)
        XCTAssertEqual(ModeCatalog.select(from: modes, width: 1920, height: 1080, refreshRate: 50)?.id, 3)
        // 30 Hz modes stay reachable through explicit selection.
        XCTAssertEqual(ModeCatalog.select(from: modes, width: 1920, height: 1080, refreshRate: 30)?.id, 2)
        XCTAssertNil(ModeCatalog.select(from: modes, width: 1920, height: 1080, refreshRate: 144))
        // 60 Hz is split between 59.94 and 60.0 within tolerance.
        let nearlySixty = [mode(10, 2560, 1440, refresh: 59.94), mode(11, 2560, 1440, refresh: 30)]
        XCTAssertEqual(ModeCatalog.select(from: nearlySixty, width: 2560, height: 1440, refreshRate: 60)?.id, 10)
    }

    func testSelectCanForceNativeOrHiDPI() {
        let modes = sampleModes
        XCTAssertEqual(ModeCatalog.select(from: modes, width: 1920, height: 1080, refreshRate: nil, preferHiDPI: false)?.id, 4)
        XCTAssertEqual(ModeCatalog.select(from: modes, width: 1920, height: 1080, refreshRate: nil, preferHiDPI: true)?.id, 1)
        // 4K native has no HiDPI variant in this sample.
        XCTAssertEqual(ModeCatalog.select(from: modes, width: 3840, height: 2160, refreshRate: nil)?.id, 5)
        XCTAssertNil(ModeCatalog.select(from: modes, width: 3840, height: 2160, refreshRate: nil, preferHiDPI: true))
    }

    func testAvailableRefreshRatesRespectPreference() {
        let modes = sampleModes
        XCTAssertEqual(
            ModeCatalog.availableRefreshRates(in: modes, width: 1920, height: 1080),
            [60, 50, 30]
        )
        XCTAssertEqual(
            ModeCatalog.availableRefreshRates(in: modes, width: 1920, height: 1080, preferHiDPI: false),
            [60]
        )
        XCTAssertTrue(ModeCatalog.availableRefreshRates(in: modes, width: 1280, height: 720).isEmpty)
    }

    func testSortedForListingIsStableAndSorted() {
        let sorted = ModeCatalog.sortedForListing(sampleModes)
        XCTAssertEqual(Set(sorted.map(\.id)).count, Set(sampleModes.map(\.id)).count)
        for (lhs, rhs) in zip(sorted, sorted.dropFirst()) {
            XCTAssertTrue(
                lhs.width > rhs.width
                    || (lhs.width == rhs.width && lhs.height > rhs.height)
                    || (lhs.width == rhs.width && lhs.height == rhs.height && lhs.pixelArea >= rhs.pixelArea)
            )
        }
    }
}

final class ModeParsingTests: XCTestCase {
    func testParseResolution() {
        XCTAssertEqual(ModeCatalog.parseResolution("1920x1080"), .init(width: 1920, height: 1080, refreshRate: nil))
        XCTAssertEqual(ModeCatalog.parseResolution("1920×1080@60"), .init(width: 1920, height: 1080, refreshRate: 60))
        XCTAssertEqual(ModeCatalog.parseResolution("3840 x 2160 @ 59.94Hz"), .init(width: 3840, height: 2160, refreshRate: 59.94))
        XCTAssertEqual(ModeCatalog.parseResolution(" 1280X720@120 "), .init(width: 1280, height: 720, refreshRate: 120))
    }

    func testParseResolutionRejectsInvalidInput() {
        XCTAssertNil(ModeCatalog.parseResolution(""))
        XCTAssertNil(ModeCatalog.parseResolution("1920"))
        XCTAssertNil(ModeCatalog.parseResolution("1920x"))
        XCTAssertNil(ModeCatalog.parseResolution("x1080"))
        XCTAssertNil(ModeCatalog.parseResolution("0x1080"))
        XCTAssertNil(ModeCatalog.parseResolution("1920x1080@"))
        XCTAssertNil(ModeCatalog.parseResolution("1920x1080@abc"))
        XCTAssertNil(ModeCatalog.parseResolution("1920x1080@0"))
    }
}

final class StateStoreTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUpWithError() throws {
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DisplayStewardTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    func testDefaultStateIsEmptyWhenFileMissing() {
        let store = StateStore(url: tempDirectory.appendingPathComponent("state.json"))
        XCTAssertEqual(store.load(), RuntimeState())
        XCTAssertEqual(store.load().parkedDisplays, [:])
        XCTAssertNil(store.load().activeSceneID)
    }

    func testMutatePersistsAcrossStoreInstances() {
        let url = tempDirectory.appendingPathComponent("nested/dir/state.json")
        let store = StateStore(url: url)

        store.mutate { state in
            state.parkedDisplays["1"] = "Built-in Retina Display"
            state.knownDisplayNames["2"] = "VG2481-4K"
            state.activeSceneID = BuiltinScene.onlyExternal.rawValue
            state.watchdogToken = "token-123"
        }

        let reader = StateStore(url: url)
        let state = reader.load()
        XCTAssertEqual(state.parkedDisplays, ["1": "Built-in Retina Display"])
        XCTAssertEqual(state.knownDisplayNames, ["2": "VG2481-4K"])
        XCTAssertEqual(state.activeSceneID, "only-external")
        XCTAssertEqual(state.watchdogToken, "token-123")

        reader.mutate { state in
            state.parkedDisplays.removeValue(forKey: "1")
            state.activeSceneID = nil
        }
        let reloaded = store.load()
        XCTAssertTrue(reloaded.parkedDisplays.isEmpty)
        XCTAssertNil(reloaded.activeSceneID)
        XCTAssertEqual(reloaded.watchdogToken, "token-123")
    }

    func testMutateWithoutChangesStillReturnsState() {
        let url = tempDirectory.appendingPathComponent("state.json")
        let store = StateStore(url: url)
        let first = store.mutate { $0.activeSceneID = "extend" }
        XCTAssertEqual(first.state.activeSceneID, "extend")
        let second = store.mutate { $0.activeSceneID = "extend" }
        XCTAssertEqual(second.state.activeSceneID, "extend")
    }

    func testCorruptFileFallsBackToEmptyState() throws {
        let url = tempDirectory.appendingPathComponent("state.json")
        try Data("not json at all".utf8).write(to: url)
        let store = StateStore(url: url)
        XCTAssertEqual(store.load(), RuntimeState())

        store.mutate { $0.parkedDisplays["1"] = "Built-in" }
        XCTAssertEqual(store.load().parkedDisplays, ["1": "Built-in"])
    }

    func testLegacyPartialJSONIsTolerated() throws {
        let url = tempDirectory.appendingPathComponent("state.json")
        let json = #"{"parkedDisplays":{"1":"Built-in"},"activeSceneID":"only-external"}"#
        try Data(json.utf8).write(to: url)
        let state = StateStore(url: url).load()
        XCTAssertEqual(state.parkedDisplays, ["1": "Built-in"])
        XCTAssertEqual(state.activeSceneID, "only-external")
        XCTAssertTrue(state.knownDisplayNames.isEmpty)
        XCTAssertNil(state.watchdogToken)
    }
}

final class BuiltinSceneTests: XCTestCase {
    func testSceneIdentifiersRoundTrip() {
        for scene in BuiltinScene.allCases {
            XCTAssertEqual(BuiltinScene(rawValue: scene.rawValue), scene)
            XCTAssertFalse(scene.title.isEmpty)
            XCTAssertFalse(scene.detail.isEmpty)
        }
        XCTAssertEqual(BuiltinScene.allCases.map(\.rawValue), ["only-external", "extend", "restore"])
    }
}

final class WatchdogTests: XCTestCase {
    func testNormalLaunchIsNotWatchdogMode() {
        XCTAssertNil(Watchdog.requestedToken(in: ["/Applications/DisplaySteward.app/Contents/MacOS/DisplaySteward"]))
        XCTAssertNil(Watchdog.requestedToken(in: ["DisplaySteward", "-psn_0_12345"]))
        XCTAssertNil(Watchdog.requestedToken(in: ["DisplaySteward", "--watchdog"]))
        XCTAssertNil(Watchdog.requestedToken(in: ["DisplaySteward", "--watchdog", ""]))
    }

    func testWatchdogTokenIsReadRegardlessOfPosition() {
        let token = "8E2C7BC8-C595-4EDD-A03A-FB137EB0CAEC"
        XCTAssertEqual(Watchdog.requestedToken(in: ["DisplaySteward", "--watchdog", token]), token)
        XCTAssertEqual(Watchdog.requestedToken(in: ["DisplaySteward", "-psn_0_1", "--watchdog", token]), token)
        XCTAssertEqual(Watchdog.requestedToken(in: ["DisplaySteward", "--watchdog", token, "--extra"]), token)
    }
}


final class SemanticVersionTests: XCTestCase {
    func testNewerPatchIsDetected() {
        XCTAssertTrue(SemanticVersion.isNewer("2.1.0", than: "2.0.1"))
        XCTAssertTrue(SemanticVersion.isNewer("v2.10.0", than: "2.9.9"))
        XCTAssertTrue(SemanticVersion.isNewer("3.0", than: "2.9.9"))
    }

    func testSameOrOlderIsNotNewer() {
        XCTAssertFalse(SemanticVersion.isNewer("2.1.0", than: "2.1.0"))
        XCTAssertFalse(SemanticVersion.isNewer("v2.1.0", than: "2.1.0"))
        XCTAssertFalse(SemanticVersion.isNewer("2.0.9", than: "2.0.10"))
    }

    func testSuffixAndWhitespaceAreIgnored() {
        XCTAssertTrue(SemanticVersion.isNewer(" 2.2.0-beta.1 ", than: "2.1.9"))
        XCTAssertEqual(SemanticVersion.components("v2.1.0+build 7"), [2, 1, 0])
    }
}
