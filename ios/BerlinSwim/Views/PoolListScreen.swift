import BadKit
import SwiftUI

/// Weather-app style list: a hero for the best option, then one card per pool.
struct PoolListScreen: View {
    @Environment(AppModel.self) private var model
    @State private var showAll = false
    @State private var showLate = false

    private var favorites: [SwimPlan] { model.plans.filter { model.isFavorite($0.pool) } }
    private var reachable: [SwimPlan] {
        model.plans.filter { !model.isFavorite($0.pool) && $0.status <= .tight }
    }
    /// Open today, but not in time for the chosen swim length / travel.
    private var late: [SwimPlan] {
        model.plans.filter { !model.isFavorite($0.pool) && $0.status > .tight && $0.missedToday }
    }
    private var others: [SwimPlan] {
        model.plans.filter { !model.isFavorite($0.pool) && $0.status > .tight && !$0.missedToday }
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.poolPath) {
            ScrollView {
                LazyVStack(spacing: 14) {
                    header
                    FilterBar()
                    if let error = model.errorMessage {
                        Label(error, systemImage: "wifi.exclamationmark")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(10)
                            .glassEffect(.regular, in: .capsule)
                    }
                    section("Favoriten", favorites)
                    section(model.travelKnown ? "Erreichbar" : "Jetzt offen", reachable)
                    if noneLeftToday { noneLeftTodayView }
                    if !late.isEmpty { collapsible(lateTitle, late, isExpanded: $showLate) }
                    if !others.isEmpty { collapsible("Geschlossen", others, isExpanded: $showAll) }
                    if model.plans.isEmpty { emptyState }
                    footer
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .frame(maxWidth: 720) // iPad: readable column instead of full-width cards
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .bottom) // content fades out under the bottom bar
            .background(WaterBackground(status: model.plans.first?.status, date: model.now).ignoresSafeArea())
            .refreshable { await model.refresh(force: true) }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar {
                // System bottom toolbar: standard icon size, glass grouping, and the OS relocates it on
                // size classes / reserved regions (iPhone Duo, iPad).
                ToolbarItem(placement: .bottomBar) {
                    Button { model.sheet = .settings } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Einstellungen")
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { model.sheet = .map } label: { Image(systemName: "map") }
                        .accessibilityLabel("Karte")
                    Button { model.sheet = .search } label: { Image(systemName: "magnifyingglass") }
                        .accessibilityLabel("Suche")
                }
            }
            .navigationDestination(for: Pool.self) { pool in
                PoolPager(plans: model.plans.contains { $0.pool.id == pool.id } ? model.plans : [model.plan(for: pool)],
                          selected: pool)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 2) {
            Text("Schwimmen gehen?")
                .font(.largeTitle.bold()) // scales with Dynamic Type
            if model.travelKnown {
                TrainingPickers().padding(.top, 16)
            } else {
                // No usable position: swim length / travel are hidden, a short note explains why.
                Text(model.tooFarFromBerlin ? "Du bist nicht in Berlin. Bäder nach Öffnungszeit sortiert."
                     : model.locationPending ? "Standort wird ermittelt. Bäder vorerst nach Öffnungszeit sortiert."
                     : "Standort nicht geteilt. Bäder nach Öffnungszeit sortiert.")
                    .font(.caption).opacity(0.9).padding(.top, 8)
                if model.locationDenied {
                    Button("Standort freigeben") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .padding(.top, 4)
                }
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.15), radius: 4)
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ plans: [SwimPlan]) -> some View {
        if !plans.isEmpty {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            cards(plans)
        }
    }

    /// "erreichbar" only makes sense when travel time is part of the plan.
    private var lateTitle: LocalizedStringKey {
        model.travelKnown && model.preferences.travelSet ? "Nicht rechtzeitig erreichbar" : "Heute zu spät"
    }

    private func collapsible(_ title: LocalizedStringKey, _ plans: [SwimPlan], isExpanded: Binding<Bool>) -> some View {
        DisclosureGroup(isExpanded: isExpanded) {
            LazyVStack(spacing: 12) { cards(plans) }.padding(.top, 8)
        } label: {
            Text(title)
                .font(.headline).foregroundStyle(.white)
        }
        .tint(.white)
        .padding(.horizontal, 4)
    }

    private func cards(_ plans: [SwimPlan]) -> some View {
        ForEach(plans) { plan in
            NavigationLink(value: plan.pool) { PoolCard(plan: plan) }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(model.isFavorite(plan.pool) ? "Aus Favoriten entfernen" : "Zu Favoriten",
                           systemImage: model.isFavorite(plan.pool) ? "star.slash" : "star") {
                        model.toggleFavorite(plan.pool)
                    }
                    Button("Route", systemImage: "arrow.triangle.turn.up.right.diamond") {
                        RoutingService.openDirections(to: plan.pool, mode: model.preferences.travelMode)
                    }
                }
        }
    }

    /// Data is there, but nothing is reachable with enough time anymore today.
    private var noneLeftToday: Bool {
        !model.plans.isEmpty && !model.plans.contains { $0.status <= .tight }
    }

    /// The pool that opens next (any pool in the current filters).
    private var nextUp: (plan: SwimPlan, start: Date)? {
        model.plans.compactMap { p in p.nextWindow.map { (p, $0.start) } }
            .filter { $0.1 > model.now }
            .min { $0.1 < $1.1 }
    }

    /// Centered placeholder like the widget's: moon, message, and the next pool to open (tappable).
    private var noneLeftTodayView: some View {
        VStack(spacing: 8) {
            Image(systemName: "moon.zzz.fill")
                .font(.largeTitle)
                .imageScale(.large)
                .padding(.bottom, 4)
            Text(model.travelKnown ? "Heute kein Bad mehr erreichbar" : "Heute kein Bad mehr offen")
                .font(.title3.weight(.semibold))
            if let next = nextUp {
                // Plain text (still tappable): "Stadtbad … / öffnet morgen um 06:00 Uhr"
                NavigationLink(value: next.plan.pool) {
                    VStack(spacing: 2) {
                        Text(next.plan.pool.shortName)
                            .font(.subheadline.weight(.semibold))
                        Text(Fmt.opens(next.start, relativeTo: model.now))
                            .font(.subheadline)
                            .monospacedDigit()
                    }
                    .opacity(0.85)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private var emptyState: some View {
        ContentUnavailableView("Keine Bäder", systemImage: "drop",
                               description: Text("Lade Daten oder lockere die Filter."))
            .foregroundStyle(.white)
    }

    private var footer: some View {
        VStack(spacing: 4) {
            if let feed = model.feed {
                Text("Daten: berlinerbaeder.de · Stand \(Fmt.weekdayClock(feed.generatedAt))")
            }
            Text("Angaben ohne Gewähr – Hinweise vor Ort beachten.")
        }
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.85))
        .padding(.top, 12)
    }
}

/// List card, like a city row in the Weather app: full name and status on top, facts as chips.
struct PoolCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let plan: SwimPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if dynamicTypeSize.isAccessibilitySize {
                accessibilityHeader // very large text: name on top, time below, nothing truncated
            } else {
                standardHeader
            }
            chips
        }
        .foregroundStyle(.white)
        .padding(16)
        .background {
            WaterBackground(status: plan.status, date: model.now)
                .opacity(0.55)
                .clipShape(.rect(cornerRadius: 22))
        }
        .glassEffect(.clear.interactive(), in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }

    private var accessibilityHeader: some View {
        let time = plan.timeLines(relativeTo: model.now)
        return VStack(alignment: .leading, spacing: 4) {
            Text(plan.pool.shortName).font(.title3.weight(.semibold))
            Text([time.caption, time.value].filter { !$0.isEmpty }.joined(separator: " "))
                .font(.title3.monospacedDigit())
                .foregroundStyle(plan.status == .tight ? plan.status.color : .white)
        }
    }

    private var standardHeader: some View {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                // No favourite star: favourites have their own section on the home screen.
                Text(plan.pool.shortName)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                // Same two lines as the widget: status icon + caption, value below.
                let time = plan.timeLines(relativeTo: model.now)
                // Each line sits in a box with the name's line height and baseline, so caption and
                // value share the baselines of the name's first and second line.
                VStack(alignment: .trailing, spacing: 0) {
                    nameLine {
                        HStack(spacing: 3) {
                            // Open/tight need no icon ("schwimmen bis", "Schwimmzeit", "nur noch" say it all).
                            if plan.status > .tight {
                                Image(systemName: plan.status.symbol)
                                    .font(.caption2)
                                    .foregroundStyle(.white, plan.status.color)
                            }
                            Text(time.caption)
                                // "nur noch" in the warning color
                                .foregroundStyle(plan.status == .tight ? plan.status.color : .white)
                        }
                        .font(.footnote.weight(.medium))
                    }
                    if !time.value.isEmpty {
                        nameLine {
                            Text(time.value)
                                .font(.title3.monospacedDigit()).fontWeight(.semibold)
                                .contentTransition(.numericText())
                        }
                    }
                }
                .fixedSize()
            }
    }

    private var chips: some View {
            FlowLayout(spacing: 6) {
                if plan.travelKnown { FactChip(text: plan.travelText, symbol: TravelMode.travelSymbol) }
                if let lane = plan.window?.laneLength ?? plan.pool.laneLength { FactChip(text: "\(lane) m") }
                if let t = plan.pool.waterTempC { FactChip(text: Fmt.temperature(t)) }
                if plan.status <= .tight, let o = plan.occupancy { FactChip(text: o.shortTitle, symbol: "person.2.fill", tint: o.color) }
                if let w = plan.womenOnlyText { FactChip(text: w, symbol: "figure.stand.dress") }
                if plan.window?.isWomenOnly == true { FactChip(text: String(localized: "nur Frauen"), symbol: "figure.stand.dress") }
                if !plan.pool.warnings.isEmpty, plan.status != .closed {
                    FactChip(text: String(localized: "Hinweis"), symbol: "exclamationmark.circle")
                }
            }
    }

    /// One line with exactly the height and baseline of a name line (title3 semibold).
    private func nameLine<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ZStack(alignment: Alignment(horizontal: .trailing, vertical: .firstTextBaseline)) {
            Text(verbatim: "Ag").font(.title3.weight(.semibold)).hidden()
            content()
        }
    }
}

struct FilterBar: View {
    @Environment(AppModel.self) private var model

    private let quick: [Feature] = [.sauna, .accessible]

    var body: some View {
        @Bindable var model = model
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    // 50 m = lane-length minimum (same setting the planner uses per pool area)
                    Button {
                        withAnimation(.snappy) {
                            model.preferences.minLaneLength = model.preferences.minLaneLength == 50 ? nil : 50
                        }
                    } label: { chip("50 m", "ruler.fill", active: model.preferences.minLaneLength == 50) }
                    .buttonStyle(.plain)
                    ForEach(quick) { f in
                        let on = model.preferences.requiredFeatures.contains(f)
                        Button {
                            withAnimation(.snappy) {
                                if on { model.preferences.requiredFeatures.remove(f) }
                                else { model.preferences.requiredFeatures.insert(f) }
                            }
                        } label: { chip(f.title, f.symbol, active: on) }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.vertical, 4)
            .containerRelativeFrame(.horizontal, alignment: .center) // centred while it fits, scrolls otherwise
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    /// Toggle chip: active = solid white with checkmark, inactive = clear glass.
    private func chip(_ title: String, _ symbol: String, active: Bool) -> some View {
        HStack(spacing: 5) { // explicit gap: Label's default icon–title spacing is a bit wide
            ZStack { // both stacked: the slot is as wide as the wider of the two, so the chip keeps its size when toggled
                Image(systemName: symbol).opacity(active ? 0 : 1)
                Image(systemName: "checkmark").opacity(active ? 1 : 0)
            }
            Text(title).fontWeight(.semibold).hidden() // reserves the bold width, so medium ↔ semibold doesn't resize
                .overlay { Text(title) }
        }
            .imageScale(.small)
            .frame(height: 18) // fixed: symbols differ in glyph height (sauna, wheelchair…) and must not change the chip height
            .font(.footnote.weight(active ? .semibold : .medium)) // secondary: smaller than the two main dropdowns
            .foregroundStyle(active ? Color(red: 0.05, green: 0.40, blue: 0.75) : .white)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(active ? AnyShapeStyle(.white) : AnyShapeStyle(.clear), in: .capsule)
            .glassEffect(active ? .clear.interactive() : .regular.interactive(), in: .capsule) // off: milky, unlike the clear dropdowns above
            .accessibilityAddTraits(active ? .isSelected : [])
            .padding(.vertical, 4).contentShape(.rect) // ≥ 44 pt tap target without changing the look
    }
}

/// Training duration and travel mode as two centred dropdowns right under the title.
struct TrainingPickers: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            ViewThatFits(in: .horizontal) { // side by side if it fits, else stacked
                HStack(spacing: 10) { duration; travel }
                    .frame(maxWidth: 360) // both chips share the width equally
                VStack(spacing: 8) { duration; travel }
                    .frame(maxWidth: 240)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var duration: some View {
        Menu {
            Picker("Schwimmdauer", selection: model.trainingBinding) {
                Text("Beliebig").tag(Int?.none)
                ForEach(AppModel.trainingOptions, id: \.self) { Text(Fmt.minutes($0)).tag(Int?.some($0)) }
            }
        } label: {
            pickerChip(model.preferences.trainingSet ? Fmt.minutes(model.preferences.trainingMinutes) : String(localized: "Schwimmdauer"),
                       model.preferences.trainingSet ? "figure.pool.swim" : nil, active: model.preferences.trainingSet)
        }
        .accessibilityLabel("Schwimmdauer")
        .accessibilityValue(model.preferences.trainingSet ? Fmt.minutes(model.preferences.trainingMinutes) : String(localized: "Beliebig"))
    }

    @ViewBuilder private var travel: some View {
        if model.travelKnown { // travel mode is meaningless without a location
            Menu {
                Picker("Anreise", selection: model.travelBinding) {
                    Text("Beliebig").tag(TravelMode?.none)
                    ForEach(TravelMode.allCases) { Label($0.title, systemImage: $0.symbol).tag(TravelMode?.some($0)) }
                }
            } label: {
                pickerChip(model.preferences.travelSet ? model.preferences.travelMode.title : String(localized: "Anreise"),
                           model.preferences.travelSet ? model.preferences.travelMode.symbol : nil,
                           active: model.preferences.travelSet)
            }
            .accessibilityLabel("Anreise")
            .accessibilityValue(model.preferences.travelSet ? model.preferences.travelMode.title : String(localized: "Beliebig"))
        }
    }

    /// Not chosen: clear glass with just the heading (like an unset filter). Chosen: solid white with the value.
    private func pickerChip(_ title: String, _ symbol: String?, active: Bool) -> some View {
        HStack(spacing: 6) {
            if let symbol {
                // the swimmer is a flat, wide glyph and looks smaller than the upright figures: one step up
                Image(systemName: symbol).imageScale(symbol == "figure.pool.swim" ? .medium : .small)
            }
            Text(title)
            Image(systemName: "chevron.down").font(.caption2.weight(.bold)).opacity(0.8)
        }
        .frame(maxWidth: .infinity).frame(height: 24) // fixed: a taller symbol (tram) must not enlarge the chip
        .imageScale(.small)
        .font(.subheadline.weight(active ? .semibold : .medium))
        .foregroundStyle(active ? Color(red: 0.05, green: 0.40, blue: 0.75) : .white)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(active ? AnyShapeStyle(.white) : AnyShapeStyle(.clear), in: .capsule)
        .glassEffect(.clear.interactive(), in: .capsule)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

#if DEBUG
// MARK: - Previews

#Preview("Startseite · 17:30") {
    RootView().environment(AppModel.preview())
        .preferredColorScheme(.dark)
}

#Preview("Startseite · 21:15") {
    RootView().environment(AppModel.preview(hour: 21, minute: 15))
        .preferredColorScheme(.dark)
}

#Preview("Startseite · ohne Standort") {
    RootView().environment(AppModel.preview(location: false))
        .preferredColorScheme(.dark)
}

#Preview("Startseite · alles zu (23:00)") {
    RootView().environment(AppModel.preview(hour: 23, minute: 0))
        .preferredColorScheme(.dark)
}

#Preview("Karten – alle Zustände") {
    let model = AppModel.preview { $0.showOutOfService = true }
    // one card per status, plus a women-only hint and a long name if available
    let byStatus = Dictionary(grouping: model.plans, by: \.status).compactMap { $0.value.first }
        .sorted { $0.status < $1.status }
    let shown = Set(byStatus.map(\.id))
    let extras = model.plans.filter { !shown.contains($0.id) && ($0.womenOnlyToday != nil || $0.pool.shortName.count > 35) }
    ScrollView {
        VStack(spacing: 14) {
            ForEach(byStatus + extras.prefix(2)) { PoolCard(plan: $0) }
        }
        .padding(16)
    }
    .background(WaterBackground(status: .goNow, date: PreviewData.now()).ignoresSafeArea())
    .environment(model)
    .preferredColorScheme(.dark)
}

#Preview("Filterleiste") {
    FilterBar()
        .padding()
        .background(WaterBackground(status: .goNow, date: PreviewData.now()))
        .environment(AppModel.preview { $0.minLaneLength = 50 })
        .preferredColorScheme(.dark)
}
#endif
