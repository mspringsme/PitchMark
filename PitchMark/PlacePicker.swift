//
//  PlacePicker.swift
//  PitchMark
//
//  "Find a Place" (2026-12-04, user's call - option 2): a map-first picker.
//  Apple Maps search as you type, biased to the area on the map and to
//  parks / fields / schools; results as pins; long-press to drop a pin
//  exactly on the field; recent places first; paste a Google Maps link to
//  drop the pin from Google (no Google account or key); type it in as a
//  fallback. Directions open in each phone's preferred map app.
//

import SwiftUI
import MapKit
import CoreLocation
import Combine

// MARK: - Google Maps links

enum GoogleMapsLink {
    /// A short link that has to be followed to its full form first.
    static func isShortLink(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        return host == "maps.app.goo.gl" || host == "goo.gl" || host == "g.co"
    }

    static func isGoogleMaps(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        return isShortLink(url) || host.contains("google.") && (url.path.contains("/maps") || host.hasPrefix("maps."))
    }

    /// The place in a full Google Maps link: its pin (most exact first -
    /// a place page's !3d!4d, then @lat,lng, then q/ll/query/destination
    /// coordinates) and its name from /place/NAME/. Nil when the link
    /// holds no location.
    static func place(from url: URL) -> TourneyPlace? {
        let text = url.absoluteString.removingPercentEncoding ?? url.absoluteString
        var coordinate: (Double, Double)? = nil
        if let m = text.firstMatch(of: /!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)/) {
            coordinate = (Double(m.1) ?? 0, Double(m.2) ?? 0)
        } else if let m = text.firstMatch(of: /@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)/) {
            coordinate = (Double(m.1) ?? 0, Double(m.2) ?? 0)
        } else {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            for key in ["q", "ll", "query", "destination", "center"] {
                guard let value = items.first(where: { $0.name == key })?.value,
                      let m = value.firstMatch(of: /^\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\s*$/) else { continue }
                coordinate = (Double(m.1) ?? 0, Double(m.2) ?? 0)
                break
            }
        }
        var name = ""
        if let m = text.firstMatch(of: /\/place\/([^\/@?]+)/) {
            name = String(m.1).replacingOccurrences(of: "+", with: " ")
        } else if let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                    .first(where: { $0.name == "q" || $0.name == "query" })?.value,
                  q.firstMatch(of: /^\s*-?\d/) == nil {
            name = q
        }
        guard let coordinate, abs(coordinate.0) <= 90, abs(coordinate.1) <= 180 else { return nil }
        return TourneyPlace(name: name.trimmingCharacters(in: .whitespaces), address: "",
                            latitude: coordinate.0, longitude: coordinate.1)
    }

    /// The first link in pasted text (Google's Share adds words around it).
    static func firstURL(in text: String) -> URL? {
        text.split(whereSeparator: { $0.isWhitespace })
            .compactMap { URL(string: String($0)) }
            .first { $0.scheme?.hasPrefix("http") == true }
    }

    /// Follows a short link to the full one.
    static func resolve(_ url: URL) async -> URL {
        guard isShortLink(url) else { return url }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let final = try? await URLSession.shared.data(for: request).1.url
        return final ?? url
    }
}

// MARK: - Recent places and the preferred map app

/// The last places picked on this phone - first in the picker.
enum RecentPlaces {
    static let key = "recentPlaces"
    static let limit = 8

    static func list(_ defaults: UserDefaults = .standard) -> [TourneyPlace] {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode([Stored].self, from: data) else { return [] }
        return stored.map(\.place)
    }

    static func add(_ place: TourneyPlace, _ defaults: UserDefaults = .standard) {
        guard !place.isEmpty else { return }
        defaults.set(try? JSONEncoder().encode(adding(place, to: list(defaults)).map(Stored.init)), forKey: key)
    }

    /// Newest first, no repeats (same name and spot), at most `limit`.
    static func adding(_ place: TourneyPlace, to list: [TourneyPlace]) -> [TourneyPlace] {
        func same(_ a: TourneyPlace, _ b: TourneyPlace) -> Bool {
            a.name.lowercased() == b.name.lowercased() && a.address.lowercased() == b.address.lowercased()
        }
        return Array(([place] + list.filter { !same($0, place) }).prefix(limit))
    }

    private struct Stored: Codable {
        var name: String, address: String, latitude: Double?, longitude: Double?
        init(_ p: TourneyPlace) { name = p.name; address = p.address; latitude = p.latitude; longitude = p.longitude }
        var place: TourneyPlace { TourneyPlace(name: name, address: address, latitude: latitude, longitude: longitude) }
    }
}

extension TourneyMapApp {
    static let preferredKey = "preferredMapApp"

    /// This phone's usual map app - the last one used for directions.
    static var preferred: TourneyMapApp {
        TourneyMapApp(rawValue: UserDefaults.standard.string(forKey: preferredKey) ?? "") ?? .apple
    }

    /// The apps in order, the preferred one first.
    static func ordered(preferred: TourneyMapApp) -> [TourneyMapApp] {
        [preferred] + allCases.filter { $0 != preferred }
    }
}

// MARK: - Search as you type

@MainActor
final class PlaceSearchModel: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var query = "" { didSet { completer.queryFragment = query } }
    @Published private(set) var suggestions: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest, .address]
    }

    /// Suggestions near what the map shows.
    func bias(to region: MKCoordinateRegion) { completer.region = region }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let results = completer.results
        Task { @MainActor in self.suggestions = Array(results.prefix(8)) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.suggestions = [] }
    }

    /// A suggestion (or the typed words) as places, near the map.
    func places(for completion: MKLocalSearchCompletion?, text: String, near region: MKCoordinateRegion) async -> [MKMapItem] {
        let request = completion.map { MKLocalSearch.Request(completion: $0) } ?? MKLocalSearch.Request()
        if completion == nil { request.naturalLanguageQuery = text }
        request.region = region
        return (try? await MKLocalSearch(request: request).start().mapItems) ?? []
    }
}

// MARK: - The picker

struct PlacePickerView: View {
    let initialQuery: String
    let onPick: (TourneyPlace) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var search = PlaceSearchModel()
    @State private var position: MapCameraPosition = .automatic
    @State private var region: MKCoordinateRegion? = nil
    @State private var results: [MKMapItem] = []
    @State private var picked: TourneyPlace? = nil
    @State private var pickedName = ""
    @State private var recent: [TourneyPlace] = RecentPlaces.list()
    @State private var showManual = false
    @State private var manualName = ""
    @State private var manualAddress = ""
    @State private var message: String? = nil
    @FocusState private var searchFocused: Bool

    private var mapRegion: MKCoordinateRegion {
        region ?? MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35),
                                     span: MKCoordinateSpan(latitudeDelta: 30, longitudeDelta: 30))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar
                ZStack(alignment: .top) {
                    map
                    if searchFocused, !search.query.isEmpty, !search.suggestions.isEmpty {
                        suggestionList
                    } else if searchFocused, search.query.isEmpty, !recent.isEmpty {
                        recentList
                    }
                }
                bottomPanel
            }
            .navigationTitle("Find a Place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear(perform: start)
        }
    }

    // MARK: Pieces

    private var searchBar: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Park, field, school or address", text: $search.query)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .onSubmit { Task { await runSearch(nil) } }
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("place.search")
                if !search.query.isEmpty {
                    Button { search.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemBackground)))
            HStack(spacing: 8) {
                Button { Task { await pasteGoogleLink() } } label: {
                    Label("Paste Google Maps Link", systemImage: "doc.on.clipboard")
                }
                .accessibilityIdentifier("place.pasteGoogle")
                Spacer()
                Button { showManual.toggle() } label: { Label("Type It In", systemImage: "keyboard") }
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
            .tint(Color.pitchMarkActiveGray)
            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $position) {
                ForEach(results, id: \.self) { item in
                    Annotation(item.name ?? "Place", coordinate: item.placemark.coordinate) {
                        Button { pick(item) } label: {
                            Image(systemName: "mappin.circle.fill")
                                .font(.title)
                                .foregroundStyle(.red)
                                .background(Circle().fill(.white))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let picked, let c = picked.coordinate {
                    Marker(picked.name.isEmpty ? "Here" : picked.name, coordinate: c).tint(.green)
                }
                UserAnnotation()
            }
            .mapStyle(.hybrid)
            .onMapCameraChange(frequency: .onEnd) { context in
                region = context.region
                search.bias(to: context.region)
            }
            .gesture(LongPressGesture(minimumDuration: 0.4)
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                .onEnded { value in
                    guard case .second(true, let drag?) = value,
                          let c = proxy.convert(drag.location, from: .local) else { return }
                    Task { await dropPin(at: c) }
                })
            .overlay(alignment: .bottom) {
                if picked == nil {
                    Text("Long-press the map to drop a pin on the field")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().fill(.regularMaterial))
                        .padding(.bottom, 8)
                }
            }
            .accessibilityIdentifier("place.map")
        }
    }

    private var suggestionList: some View {
        List(search.suggestions, id: \.self) { s in
            Button {
                Task { await runSearch(s) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).foregroundStyle(.primary)
                    if !s.subtitle.isEmpty { Text(s.subtitle).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .accessibilityIdentifier("place.suggestion")
        }
        .listStyle(.plain)
        .frame(maxHeight: 300)
    }

    private var recentList: some View {
        List {
            Section("Recent") {
                ForEach(Array(recent.enumerated()), id: \.offset) { _, place in
                    Button {
                        searchFocused = false
                        select(place)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name.isEmpty ? place.address : place.name).foregroundStyle(.primary)
                            if !place.name.isEmpty, !place.address.isEmpty {
                                Text(place.address).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("place.recent")
                }
            }
        }
        .listStyle(.plain)
        .frame(maxHeight: 300)
    }

    @ViewBuilder
    private var bottomPanel: some View {
        if showManual {
            VStack(spacing: 8) {
                TextField("Name", text: $manualName).textFieldStyle(.roundedBorder)
                TextField("Address", text: $manualAddress).textFieldStyle(.roundedBorder)
                Button("Use Without a Map Pin") {
                    finish(TourneyPlace(name: manualName.trimmingCharacters(in: .whitespaces),
                                        address: manualAddress.trimmingCharacters(in: .whitespaces)))
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.pitchMarkActiveGray)
                .disabled(manualName.trimmingCharacters(in: .whitespaces).isEmpty
                          && manualAddress.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        } else if let picked {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Name (e.g. Field 3 at Sycamore Park)", text: $pickedName)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("place.name")
                if !picked.address.isEmpty {
                    Text(picked.address).font(.caption).foregroundStyle(.secondary)
                }
                Button {
                    var place = picked
                    place.name = pickedName.trimmingCharacters(in: .whitespaces)
                    finish(place)
                } label: {
                    Text("Use This Place").font(.headline).frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.pitchMarkActiveGray)
                .accessibilityIdentifier("place.use")
            }
            .padding(16)
        }
    }

    // MARK: Actions

    private func start() {
        if !initialQuery.isEmpty { search.query = initialQuery }
        // Start where the team last played, else where the phone is (only
        // if location was already allowed - never asked here), else wide.
        if let c = recent.first?.coordinate {
            setRegion(center: c, meters: 1500)
        } else if [.authorizedWhenInUse, .authorizedAlways].contains(CLLocationManager().authorizationStatus) {
            position = .userLocation(fallback: .automatic)
        }
    }

    private func setRegion(center: CLLocationCoordinate2D, meters: Double) {
        let r = MKCoordinateRegion(center: center, latitudinalMeters: meters, longitudinalMeters: meters)
        region = r
        position = .region(r)
        search.bias(to: r)
    }

    private func runSearch(_ completion: MKLocalSearchCompletion?) async {
        searchFocused = false
        let items = await search.places(for: completion, text: search.query, near: mapRegion)
        results = items
        message = items.isEmpty ? "Nothing found here. Move the map, try another name, or drop a pin." : nil
        if items.count == 1, let only = items.first {
            pick(only)
        } else if let first = items.first {
            setRegion(center: first.placemark.coordinate, meters: 4000)
        }
    }

    private func pick(_ item: MKMapItem) {
        select(TourneyPlaceSearchSheet.place(from: item))
    }

    private func select(_ place: TourneyPlace) {
        picked = place
        pickedName = place.name
        if let c = place.coordinate { setRegion(center: c, meters: 600) }
    }

    private func dropPin(at coordinate: CLLocationCoordinate2D) async {
        var place = TourneyPlace(name: "", address: "", latitude: coordinate.latitude, longitude: coordinate.longitude)
        if let mark = try? await CLGeocoder().reverseGeocodeLocation(
            CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)).first {
            let street = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
            let city = [mark.locality, mark.administrativeArea].compactMap { $0 }.joined(separator: ", ")
            place.address = [street, city].filter { !$0.isEmpty }.joined(separator: ", ")
            place.name = mark.areasOfInterest?.first ?? ""
        }
        picked = place
        pickedName = place.name
    }

    private func pasteGoogleLink() async {
        guard let text = UIPasteboard.general.string, let url = GoogleMapsLink.firstURL(in: text),
              GoogleMapsLink.isGoogleMaps(url) else {
            message = "Copy a link from Google Maps first (Share → Copy Link), then tap Paste."
            return
        }
        let full = await GoogleMapsLink.resolve(url)
        guard var place = GoogleMapsLink.place(from: full) else {
            message = "That link doesn't have a location in it. Try sharing the place itself."
            return
        }
        if place.address.isEmpty, let c = place.coordinate,
           let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude)).first {
            let street = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
            let city = [mark.locality, mark.administrativeArea].compactMap { $0 }.joined(separator: ", ")
            place.address = [street, city].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        message = nil
        select(place)
    }

    private func finish(_ place: TourneyPlace) {
        RecentPlaces.add(place)
        onPick(place)
        dismiss()
    }
}
