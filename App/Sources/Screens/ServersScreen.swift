import LoopwayCore
import SwiftUI

struct ServersScreen: View {
    var stage: Stage
    var shared: Namespace.ID
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.insets) private var insets
    @State private var search = ""
    @State private var area = Area.smart
    @FocusState private var isSearching: Bool

    enum Area: String, CaseIterable { case smart, ca, us, all }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 3) {
                    Text(t("servers.title"))
                        .font(.display)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.top, insets.top + 28)
                        .accessibilityAddTraits(.isHeader)
                        .id("top")
                    searchField.padding(.top, 12)
                    if search.isEmpty {
                        chips.padding(.top, 10)
                        content
                    } else {
                        results
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, insets.bottom + 110)
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: area) { withAnimation(Motion.spatial) { reader.scrollTo("top", anchor: .top) } }
        }
        .task { await model.measure() }
        .onAppear {
            #if targetEnvironment(simulator)
                if let wanted = UserDefaults.standard.string(forKey: "area").flatMap(Area.init) { area = wanted }
                if let wanted = UserDefaults.standard.string(forKey: "search") { search = wanted }
            #endif
        }
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .semibold)).foregroundStyle(palette[.onSurfaceVariant])
                .accessibilityHidden(true)
            TextField("", text: $search, prompt: Text(t("servers.search")).foregroundStyle(palette[.onSurfaceVariant]))
                .focused($isSearching)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .accessibilityLabel(t("servers.search"))
                .accessibilityIdentifier("search")
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 18)).frame(width: 44, height: 44) }
                    .foregroundStyle(palette[.onSurfaceVariant])
                    .padding(.vertical, -10)
                    .accessibilityLabel(t("servers.clear"))
            }
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 56)
        .background(palette[.surfaceHigh], in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { isSearching = true }
    }

    private var chips: some View {
        Flow {
            ForEach(Area.allCases, id: \.self) { one in
                Chip(words: t("area.\(one.rawValue)"), isOn: area == one) { withAnimation(Motion.spatial) { area = one } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var content: some View {
        if model.imported == nil {
            Text(t("servers.none")).foregroundStyle(palette[.onSurfaceVariant]).frame(maxWidth: .infinity, alignment: .leading).padding(8).padding(.top, 16)
        } else {
            switch area {
            case .smart: smart
            case .ca, .us:
                let choice = Choice.country(area.rawValue)
                ChoiceRow(choice: choice, place: 0, count: 1).padding(.top, 14)
                cities(model.cities.filter { $0.country == area.rawValue }, heading: t("servers.cities"))
            case .all:
                ForEach(countries, id: \.self) { country in
                    cities(model.cities.filter { $0.country == country }, heading: Names.country(country), country: country)
                }
            }
        }
    }

    @ViewBuilder private var smart: some View {
        let favourites = model.favourites.compactMap(Choice.init(text:)).filter(exists)
        let usual = [Choice.smart] + ["ca", "us"].filter { code in model.cities.contains { $0.country == code } }.map(Choice.country)
        // What is chosen is always in sight.
        let choices = usual.contains(model.choice) || favourites.contains(model.choice) ? usual : usual + [model.choice]
        Color.clear.frame(height: 14)
        ForEach(choices.indexed, id: \.element) { place, choice in
            ChoiceRow(choice: choice, place: place, count: choices.count, shared: shared).enters(place)
        }
        if model.settings.mode.hasVPN {
            PlaceLine().frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 8).padding(.top, 8)
        }
        if !favourites.isEmpty {
            Heading(words: t("servers.favourites"))
            ForEach(favourites.indexed, id: \.element) { place, choice in
                if case .city(let code) = choice, let city = model.cities.first(where: { $0.id == code }) {
                    CityRow(city: city, stage: stage, place: place, count: favourites.count).enters(place + 3)
                } else {
                    ChoiceRow(choice: choice, place: place, count: favourites.count).enters(place + 3)
                }
            }
        }
        let quick = model.cities.filter { model.latencies[$0.id] != nil && !favourites.contains(.city($0.id)) }
            .sorted { model.latencies[$0.id]! < model.latencies[$1.id]! }.prefix(5)
        if !quick.isEmpty { cities(Array(quick), heading: t("servers.quick")) }
    }

    private func exists(_ choice: Choice) -> Bool {
        switch choice {
        case .smart: true
        case .country(let code): model.cities.contains { $0.country == code }
        case .city(let code): model.cities.contains { $0.id == code }
        case .server(let id): model.imported?.servers.contains { $0.id == id } == true
        }
    }

    @ViewBuilder private func cities(_ cities: [AppModel.City], heading: String, country: String? = nil) -> some View {
        if !cities.isEmpty {
            Heading(words: heading)
            // A country with several cities can be chosen as a whole.
            let extra = country != nil && cities.count > 1 ? 1 : 0
            if extra == 1, let country { ChoiceRow(choice: .country(country), place: 0, count: cities.count + 1) }
            ForEach(sorted(cities).indexed, id: \.element.id) { place, city in
                CityRow(city: city, stage: stage, place: place + extra, count: cities.count + extra).enters(place + 1)
            }
        }
    }

    /// Measured ones first, quickest on top. The rest by name.
    private func sorted(_ cities: [AppModel.City]) -> [AppModel.City] {
        cities.sorted { a, b in
            switch (model.latencies[a.id], model.latencies[b.id]) {
            case (let x?, let y?) where x != y: x < y
            case (_?, nil): true
            case (nil, _?): false
            default: Names.city(a.id).localizedCompare(Names.city(b.id)) == .orderedAscending
            }
        }
    }

    private var countries: [String] {
        Set(model.cities.map(\.country)).sorted { Names.country($0).localizedCompare(Names.country($1)) == .orderedAscending }
    }

    @ViewBuilder private var results: some View {
        let words = search.trimmingCharacters(in: .whitespaces)
        let found = model.cities.filter { city in
            // In both languages: "Londres" finds London.
            [Places.name(city.id), Places.name(city.id, french: true), Names.country(city.country), Names.region(city.id) ?? "", city.id]
                .contains { $0.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        let servers = words.count < 3 ? [] : (model.imported?.servers ?? []).filter { $0.id.contains(words.lowercased()) }.prefix(20)
        if found.isEmpty, servers.isEmpty {
            VStack(spacing: 14) {
                Badge(icon: "magnifyingglass")
                Text(t("servers.nothing", words)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 56)
        }
        if !found.isEmpty { cities(found, heading: t("servers.cities")) }
        if !servers.isEmpty, found.count != 1 {
            Heading(words: t("servers.servers"))
            ForEach(Array(servers).indexed, id: \.element.id) { place, server in ChoiceRow(choice: .server(server.id), place: place, count: servers.count) }
        }
    }
}

extension Collection {
    /// With their places, for `ForEach`.
    var indexed: [(offset: Int, element: Element)] { Array(enumerated()) }
}

/// Smart, a country or a single server. A tap chooses it.
struct ChoiceRow: View {
    var choice: Choice
    var place: Int
    var count: Int
    /// The name of the chosen one travels here from the home screen.
    var shared: Namespace.ID?
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        let isOn = model.choice == choice
        Button { model.choose(choice) } label: {
            HStack(spacing: 14) {
                Badge(icon: icon, isStrong: isOn)
                VStack(alignment: .leading, spacing: 2) {
                    if let shared, isOn {
                        Text(title).font(.title2).matchedGeometryEffect(id: "choice", in: shared, properties: .position)
                    } else {
                        Text(title).font(.title2)
                    }
                    if let text { Text(text).font(.label1).foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurfaceVariant]) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isOn { Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundStyle(palette[.primary]).transition(.scale.combined(with: .opacity)) }
            }
            .foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurface])
            .padding(14)
            .card(place, of: count, tone: isOn ? .secondaryContainer : .surfaceContainer)
        }
        .buttonStyle(Soft())
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(choice.text)
    }

    private var icon: String {
        switch choice {
        case .smart: "sparkles"
        case .country("ca"): "leaf.fill"
        case .country("us"): "star.fill"
        case .country: "flag.fill"
        case .city: "building.2.fill"
        case .server: "server.rack"
        }
    }

    private var title: String {
        if case .server(let id) = choice { return "\(Names.city(String(id.prefix(6)))) \(id.split(separator: "-").last ?? "")" }
        return Sentences.choice(choice)
    }

    private var text: String? {
        switch choice {
        case .smart: t("choice.smart.text")
        case .country(let code): t("choice.country.text", model.cities.filter { $0.country == code }.count)
        case .server(let id): id
        case .city(let code): Names.about(code)
        }
    }
}

/// A city. A tap lets the card grow into the page with its servers.
struct CityRow: View {
    var city: AppModel.City
    var stage: Stage
    var place: Int
    var count: Int
    @Environment(\.palette) private var palette

    var body: some View {
        Button { stage.show("city:\(city.id)") } label: {
            CityHeader(city: city, stage: nil).card(place, of: count)
        }
        .buttonStyle(Soft())
        .grows("city:\(city.id)", on: stage)
        .accessibilityHint(t("servers.city.hint"))
        .accessibilityIdentifier("city:\(city.id)")
    }
}

/// The same in the card and on top of the page, so that it seems to stay.
struct CityHeader: View {
    var city: AppModel.City
    var stage: Stage?
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Names.city(city.id)).font(.title2).foregroundStyle(palette[.onSurface])
                Text(about).font(.label1).foregroundStyle(palette[.onSurfaceVariant])
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isChosen { Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(palette[.primary]).accessibilityLabel(t("chosen")) }
            Ping(milliseconds: model.latencies[city.id])
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var isChosen: Bool {
        switch model.choice {
        case .city(let code): code == city.id
        case .server(let id): id.hasPrefix(city.id)
        default: false
        }
    }

    private var about: String {
        let count = city.servers.count == 1 ? t("servers.one") : t("servers.count", city.servers.count)
        return [Names.about(city.id), count].joined(separator: ", ")
    }
}

/// A measured time, or nothing at all.
struct Ping: View {
    var milliseconds: Double?
    @Environment(\.palette) private var palette

    var body: some View {
        if let milliseconds {
            Text(t("ms", Selection.shown(milliseconds)))
                .font(.label1)
                .monospacedDigit()
                .foregroundStyle(palette[.onSecondaryContainer])
                .contentTransition(.numericText(value: milliseconds))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(palette[.secondaryContainer], in: Capsule())
                .fixedSize()
                .transition(.opacity)
        }
    }
}

struct CityPage: View {
    var city: AppModel.City
    var stage: Stage
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        ExpandedPage(stage: stage) {
            CityHeader(city: city, stage: stage)
        } content: {
            VStack(spacing: 3) {
                HStack(spacing: 10) {
                    Button { model.choose(.city(city.id)) } label: {
                        Label(t(isChosen ? "city.chosen" : "city.choose"), systemImage: isChosen ? "checkmark" : "arrow.right")
                    }
                    .buttonStyle(MaterialButton(kind: isChosen ? .tonal : .filled, isWide: true))
                    .accessibilityIdentifier("choose")
                    favourite(.city(city.id), size: 56)
                }
                .padding(.top, 12)
                Heading(words: t("servers.servers"))
                let servers = Selection(servers: city.servers, facts: model.facts).servers(in: city.id)
                ForEach(servers.indexed, id: \.element.id) { place, server in
                    row(server).card(place, of: servers.count).enters(place)
                }
            }
        }
    }

    private var isChosen: Bool { model.choice == .city(city.id) }

    private func row(_ server: Server) -> some View {
        let isOn = model.choice == .server(server.id)
        let fact = model.facts[server.id]
        return HStack(spacing: 0) {
            Button { model.choose(.server(server.id)) } label: {
                HStack(spacing: 14) {
                    Image(systemName: isOn ? "largecircle.fill.circle" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isOn ? palette[.primary] : palette[.outline])
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(server.id).font(.title2)
                        if let fact { Text(about(fact)).font(.label1).foregroundStyle(fact.isActive ? palette[.onSurfaceVariant] : palette[.error]) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 18)
                .padding(.vertical, 12)
                .frame(minHeight: 60)
            }
            .buttonStyle(Soft(scale: 0.985))
            .accessibilityAddTraits(isOn ? .isSelected : [])
            favourite(.server(server.id), size: 48).padding(.trailing, 8)
        }
    }

    private func about(_ fact: ServerFacts) -> String {
        fact.isActive ? (fact.gigabits > 0 ? t("server.speed", fact.gigabits) : t("server.online")) : t("server.offline")
    }

    private func favourite(_ choice: Choice, size: Double) -> some View {
        let isOn = model.isFavourite(choice)
        return Button { model.toggleFavourite(choice) } label: {
            Image(systemName: isOn ? "star.fill" : "star")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(isOn ? palette[.primary] : palette[.onSurfaceVariant])
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .background(size > 50 ? palette[.surfaceHigh] : .clear, in: Circle())
        }
        .buttonStyle(Soft(scale: 0.85))
        .sensoryFeedback(.impact(weight: .light), trigger: isOn)
        .accessibilityLabel(t(isOn ? "favourite.remove" : "favourite.add"))
    }
}
