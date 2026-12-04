import Foundation
import Testing
@testable import Kaset

@Suite("Digging sidebar section", .tags(.model))
@MainActor
struct DiggingSidebarSectionTests {
    private static let boardOrder: [DiggingDestination] = [
        .finds, .crates, .nights, .scenes, .versions, .influence, .watchList, .communityPurchases, .communityWishlist,
    ]

    @Test("Every host shows the same rows in the Main board order", arguments: DiggingHost.allCases)
    func rowsPerHost(host: DiggingHost) {
        #expect(DiggingDestination.rows(for: host, bandcampReachable: true) == Self.boardOrder)
    }

    @Test("Bandcamp rows hide in YTM and YouTube when the experience forbids Bandcamp")
    func bandcampRowsNeedBandcamp() {
        let local: [DiggingDestination] = [.finds, .crates, .nights, .scenes, .versions, .watchList]
        #expect(DiggingDestination.rows(for: .music, bandcampReachable: false) == local)
        #expect(DiggingDestination.rows(for: .youtube, bandcampReachable: false) == local)
        #expect(DiggingDestination.rows(for: .bandcamp, bandcampReachable: false) == Self.boardOrder)
    }

    @Test("Each row has its own label, icon and accessibility id")
    func rowIdentity() {
        let all = DiggingDestination.allCases
        #expect(Set(all.map(\.displayName)).count == all.count)
        #expect(Set(all.map(\.icon)).count == all.count)
        #expect(Set(all.map { AccessibilityID.Digging.sidebarItem($0) }).count == all.count)
    }

    @Test("YouTube Music routes local rows to its own pages and hops to Bandcamp for Bandcamp pages")
    func musicRouting() {
        for destination in DiggingDestination.allCases {
            if let section = destination.bandcampSection {
                #expect(NavigationItem(digging: destination) == nil)
                #expect(BandcampSection(digging: destination) == section)
            } else {
                let item = NavigationItem(digging: destination)
                #expect(item != nil)
                #expect(item?.diggingDestination == destination)
                #expect(item?.requiresSignIn == false)
            }
        }
    }

    @Test("YouTube routes local rows to its own pages and hops to Bandcamp for Bandcamp pages")
    func youtubeRouting() {
        for destination in DiggingDestination.allCases {
            if destination.bandcampSection != nil {
                #expect(YouTubeNavigationItem(digging: destination) == nil)
            } else {
                let item = YouTubeNavigationItem(digging: destination)
                #expect(item?.diggingDestination == destination)
                #expect(item?.requiresSignIn == false)
            }
        }
    }

    @Test("Bandcamp maps every row to a distinct section that maps back")
    func bandcampRouting() {
        let sections = DiggingDestination.allCases.map { BandcampSection(digging: $0) }
        #expect(Set(sections).count == sections.count)
        for destination in DiggingDestination.allCases {
            #expect(BandcampSection(digging: destination).diggingDestination == destination)
        }
        #expect(BandcampSection(digging: .watchList) == .watchlist)
        #expect(BandcampSection(digging: .influence) == .influence)
    }

    @Test("Scene pages register scene routes in YTM and YouTube; the Bandcamp stack registers its own")
    func sceneRouteRegistration() {
        for host in [DiggingHost.music, .youtube] {
            #expect(DiggingDestination.nights.registersSceneRoutes(in: host))
            #expect(DiggingDestination.scenes.registersSceneRoutes(in: host))
            #expect(!DiggingDestination.finds.registersSceneRoutes(in: host))
        }
        #expect(DiggingDestination.allCases.allSatisfy { !$0.registersSceneRoutes(in: .bandcamp) })
    }

    @Test("The Versions board splits pinned and unchecked finds and skips releases (synthetic data)")
    func versionsBoard() {
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let track = DigFind(createdAt: now, subject: DigSubject(kind: .track, title: "Synthetic Track", artist: "Synthetic Artist", ids: DigIdentifiers()))
        var pinned = DigFind(
            createdAt: now.addingTimeInterval(60),
            subject: DigSubject(kind: .track, title: "Synthetic Pinned", artist: "Synthetic Artist", ids: DigIdentifiers())
        )
        pinned.pinnedRelease = DigPinnedRelease(
            releaseID: 1,
            title: "Synthetic Release",
            artistsDisplay: "Synthetic Artist",
            confidence: .chosenByUser,
            pinnedAt: now
        )
        let release = DigFind(createdAt: now, subject: DigSubject(kind: .release, title: "Synthetic Album", artist: nil, ids: DigIdentifiers()))
        let board = DiggingVersionsBoard(finds: [track, pinned, release])
        #expect(board.pinned.map(\.id) == [pinned.id])
        #expect(board.unchecked.map(\.id) == [track.id])
        #expect(DiggingVersionsBoard(finds: [release]).isEmpty)
    }
}
