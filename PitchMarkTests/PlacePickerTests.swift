//
//  PlacePickerTests.swift
//  PitchMarkTests
//
//  Find a Place (2026-12-04, approved list): Google Maps links read
//  without Google's SDK, recent places, the preferred map app first.
//

import XCTest
@testable import PitchMark

final class PlacePickerTests: XCTestCase {
    // 1
    func testAPlaceIsReadFromEachKindOfGoogleLink() throws {
        let page = URL(string: "https://www.google.com/maps/place/Sycamore+Park+Sports+Complex/@41.98,-88.69,15z/data=!3m1!4b1!4m6!3m5!1s0x0:0x1!8m2!3d41.9812345!4d-88.6912345")!
        let p1 = try XCTUnwrap(GoogleMapsLink.place(from: page))
        XCTAssertEqual(p1.latitude ?? 0, 41.9812345, accuracy: 0.0000001, "the place page's pin, not the map centre")
        XCTAssertEqual(p1.longitude ?? 0, -88.6912345, accuracy: 0.0000001)
        XCTAssertEqual(p1.name, "Sycamore Park Sports Complex")

        let at = URL(string: "https://www.google.com/maps/@41.5,-88.1,17z")!
        let p2 = try XCTUnwrap(GoogleMapsLink.place(from: at))
        XCTAssertEqual(p2.latitude ?? 0, 41.5, accuracy: 0.0001)
        XCTAssertEqual(p2.name, "")

        let q = URL(string: "https://maps.google.com/?q=40.7128,-74.0060")!
        let p3 = try XCTUnwrap(GoogleMapsLink.place(from: q))
        XCTAssertEqual(p3.longitude ?? 0, -74.006, accuracy: 0.0001)

        XCTAssertNil(GoogleMapsLink.place(from: URL(string: "https://www.google.com/maps/search/softball+fields")!),
                     "no location in it")
    }

    // 2
    func testTheLinkIsFoundInSharedTextAndOnlyGoogleCounts() {
        let shared = "Sycamore Park Sports Complex\nhttps://maps.app.goo.gl/AbCdEf123 shared from Google Maps"
        let url = GoogleMapsLink.firstURL(in: shared)
        XCTAssertEqual(url?.absoluteString, "https://maps.app.goo.gl/AbCdEf123")
        XCTAssertTrue(url.map(GoogleMapsLink.isShortLink) == true, "a short link is followed first")
        XCTAssertTrue(GoogleMapsLink.isGoogleMaps(URL(string: "https://www.google.com/maps/place/X")!))
        XCTAssertFalse(GoogleMapsLink.isGoogleMaps(URL(string: "https://maps.apple.com/?q=X")!))
        XCTAssertFalse(GoogleMapsLink.isGoogleMaps(URL(string: "https://example.com/maps")!))
        XCTAssertNil(GoogleMapsLink.firstURL(in: "no link here"))
    }

    // 3
    func testRecentPlacesNewestFirstNoRepeatsAtMostEight() {
        var list: [TourneyPlace] = []
        for n in 1...10 { list = RecentPlaces.adding(TourneyPlace(name: "Field \(n)", address: "\(n) Main"), to: list) }
        XCTAssertEqual(list.count, 8)
        XCTAssertEqual(list.first?.name, "Field 10")
        list = RecentPlaces.adding(TourneyPlace(name: "field 5", address: "5 main"), to: list)
        XCTAssertEqual(list.first?.name, "field 5", "a repeat moves to the top")
        XCTAssertEqual(list.filter { $0.name.lowercased() == "field 5" }.count, 1, "once")
        XCTAssertEqual(RecentPlaces.adding(TourneyPlace(), to: list).count, 8, "an empty place isn't saved")
            // (adding() itself doesn't filter; add() does - checked below)
        let defaults = UserDefaults(suiteName: "PlacePickerTests")!
        defaults.removePersistentDomain(forName: "PlacePickerTests")
        RecentPlaces.add(TourneyPlace(), defaults)
        XCTAssertTrue(RecentPlaces.list(defaults).isEmpty)
        RecentPlaces.add(TourneyPlace(name: "Sycamore", address: "", latitude: 41.9, longitude: -88.7), defaults)
        XCTAssertEqual(RecentPlaces.list(defaults).first?.latitude, 41.9, "saved with its pin")
    }

    // 4
    func testThePreferredMapAppComesFirst() {
        XCTAssertEqual(TourneyMapApp.ordered(preferred: .google), [.google, .apple, .waze])
        XCTAssertEqual(TourneyMapApp.ordered(preferred: .apple), [.apple, .google, .waze])
        XCTAssertEqual(TourneyMapApp.ordered(preferred: .waze), [.waze, .apple, .google])
    }
}
