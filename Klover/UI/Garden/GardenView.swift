import SwiftUI

struct GardenView: View {
    @Environment(AppModel.self) private var app
    @State private var picked: HistoryEntry?

    var body: some View {
        let history = app.services.history.entries
        let leaves = cloverLeaves(history)
        let garden = gardenOf(leaves)
        let summary = app.services.stats.summary()
        let facts = app.services.badges.facts()
        let counted = history.counted().sorted { $0.at < $1.at }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                goalCard(summary)
                recapCard(history, summary)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(garden.clovers == 1 ? String(localized: "1 clover") : String(localized: "\(garden.clovers) clovers")).font(.title2.bold())
                        Spacer()
                    }
                    Text("Clovers grow for chapters you read, not ones you flick through to the end.").font(.footnote).foregroundStyle(.secondary)
                    if garden.clovers == 0 {
                        ContentUnavailableView { Label { Text("Finish a chapter and the first clover grows.") } icon: { CloverShape().frame(width: 56, height: 56) } }.frame(maxWidth: .infinity)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 10)], spacing: 10) {
                            ForEach(Array(zip(counted, leaves).enumerated()), id: \.offset) { _, pair in
                                Button { picked = pair.0 } label: { Clover(leaves: pair.1) }.buttonStyle(.plain)
                            }
                        }
                        .padding(14).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
                    }
                }
                luck(garden)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Badges").font(.title2.bold())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(Badge.allCases, id: \.self) { badge in BadgeTile(badge: badge, earned: badge.earned(facts)) }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Garden")
        .navigationBarTitleDisplayMode(.large)
        .alert(picked.map { $0.seriesName.isEmpty ? $0.title : $0.seriesName } ?? "", isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } })) {
            Button("OK") {}
        } message: {
            if let picked {
                Text("\(picked.title)\n\(Date(timeIntervalSince1970: Double(picked.at) / 1000).formatted(date: .long, time: .shortened))")
            }
        }
    }

    private func goalCard(_ s: StatsSummary) -> some View {
        let goal = app.settings.v.weeklyGoalMinutes
        return VStack(alignment: .leading, spacing: 8) {
            Text("This week's goal").font(.headline)
            if goal <= 0 {
                Text("No goal set. Pick one in Settings.").foregroundStyle(.secondary)
            } else {
                ProgressView(value: goalProgress(weekSeconds: s.weekSeconds, goalMinutes: goal))
                let left = goalMinutesLeft(weekSeconds: s.weekSeconds, goalMinutes: goal)
                Text(left == 0
                     ? (goal == 1 ? String(localized: "Done! You read your 1 minute this week.") : String(localized: "Done! You read your \(goal) minutes this week."))
                     : String(localized: "\(left) min to go of \(goal)."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func recapCard(_ history: [HistoryEntry], _ s: StatsSummary) -> some View {
        let recap = recapOf(history: history, summary: s, now: Int64(Date().timeIntervalSince1970 * 1000))
        return VStack(alignment: .leading, spacing: 6) {
            Text("Your week").font(.headline)
            if recap.minutes == 0, recap.chapters == 0 {
                Text("Nothing read in the last seven days yet.").foregroundStyle(.secondary)
            } else {
                Text("\(recap.minutes) min read · \(recap.chapters == 1 ? String(localized: "1 chapter finished") : String(localized: "\(recap.chapters) chapters finished")) · \(recap.activeDays == 1 ? String(localized: "1 reading day") : String(localized: "\(recap.activeDays) reading days"))")
                if let top = recap.topSeries { Text("Most read: \(top)").font(.footnote).foregroundStyle(.secondary) }
                if recap.bestDayMinutes > 0 { Text("Best day: \(recap.bestDayMinutes) min").font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func luck(_ g: Garden) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your luck").font(.headline)
            Text("Most clovers have three leaves. Four- and five-leaf ones turn up by chance, and are certain after \(fourLeafGuarantee) and \(fiveLeafGuarantee) chapters without one. Tap a clover to see what it grew from.")
                .font(.footnote).foregroundStyle(.secondary)
            HStack { Clover(leaves: 3).frame(width: 28); Text("\(g.threeLeaf) with 3 leaves"); Spacer() }
            HStack { Clover(leaves: 4).frame(width: 28); Text("\(g.fourLeaf) with 4 leaves"); Spacer() }
            HStack { Clover(leaves: 5).frame(width: 28); Text("\(g.fiveLeaf) with 5 leaves"); Spacer() }
            Text(g.untilFourGuaranteed <= 1 ? String(localized: "A 4-leaf clover is certain next chapter") : String(localized: "A 4-leaf clover is certain within \(g.untilFourGuaranteed) chapters"))
                .font(.footnote).foregroundStyle(.tint)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
    }
}

// A clover drawn from its leaves.
struct Clover: View {
    let leaves: Int

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                ForEach(0..<leaves, id: \.self) { i in
                    let angle = Double(i) / Double(leaves) * 2 * .pi - .pi / 2
                    Heart()
                        .fill(LinearGradient(colors: [leaf.opacity(0.95), leaf.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                        .frame(width: s * 0.42, height: s * 0.42)
                        .rotationEffect(.radians(angle + .pi / 2))
                        .offset(x: CGFloat(cos(angle)) * s * 0.21, y: CGFloat(sin(angle)) * s * 0.21)
                }
                if leaves >= 4 { Circle().fill(.white.opacity(0.35)).frame(width: s * 0.08) }
            }
            .frame(width: s, height: s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("\(leaves)-leaf clover")
    }

    private var leaf: Color { leaves == 5 ? .yellow : (leaves == 4 ? .teal : .green) }
}

private struct Heart: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        p.move(to: CGPoint(x: w / 2, y: h))
        p.addCurve(to: CGPoint(x: 0, y: h * 0.32), control1: CGPoint(x: w * 0.1, y: h * 0.78), control2: CGPoint(x: 0, y: h * 0.55))
        p.addArc(center: CGPoint(x: w * 0.25, y: h * 0.28), radius: w * 0.25, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addArc(center: CGPoint(x: w * 0.75, y: h * 0.28), radius: w * 0.25, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addCurve(to: CGPoint(x: w / 2, y: h), control1: CGPoint(x: w, y: h * 0.55), control2: CGPoint(x: w * 0.9, y: h * 0.78))
        return p
    }
}

struct BadgeTile: View {
    let badge: Badge
    let earned: Bool

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: badge.symbol)
                .font(.title).foregroundStyle(earned ? AnyShapeStyle(badge.tint.gradient) : AnyShapeStyle(.tertiary))
                .frame(height: 36)
            Text(badge.title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
            Text(badge.hint).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(12).frame(maxWidth: .infinity, minHeight: 120)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
        .opacity(earned ? 1 : 0.55)
        .accessibilityElement(children: .combine)
        .accessibilityValue(earned ? "Earned" : "Not earned yet")
    }
}

extension Badge {
    var title: String {
        switch self {
        case .firstChapter: String(localized: "First chapter")
        case .tenChapters: String(localized: "Ten down")
        case .fiftyChapters: String(localized: "Bookworm")
        case .hundredChapters: String(localized: "Century")
        case .streak3: String(localized: "On a roll")
        case .streak7: String(localized: "Week streak")
        case .streak30: String(localized: "Unstoppable")
        case .longDay: String(localized: "Long day")
        case .tenHours: String(localized: "Ten hours")
        case .nightOwl: String(localized: "Night owl")
        case .earlyBird: String(localized: "Early bird")
        case .goalMet: String(localized: "Goal reached")
        }
    }

    var hint: String {
        switch self {
        case .firstChapter: String(localized: "Finish a chapter")
        case .tenChapters: String(localized: "Finish 10 chapters")
        case .fiftyChapters: String(localized: "Finish 50 chapters")
        case .hundredChapters: String(localized: "Finish 100 chapters")
        case .streak3: String(localized: "3 days in a row")
        case .streak7: String(localized: "7 days in a row")
        case .streak30: String(localized: "30 days in a row")
        case .longDay: String(localized: "2 hours in one day")
        case .tenHours: String(localized: "10 hours of reading")
        case .nightOwl: String(localized: "Finish a chapter after midnight")
        case .earlyBird: String(localized: "Finish a chapter at dawn")
        case .goalMet: String(localized: "Reach your weekly goal")
        }
    }

    var symbol: String {
        switch self {
        case .firstChapter: "leaf.fill"
        case .tenChapters: "books.vertical.fill"
        case .fiftyChapters: "book.fill"
        case .hundredChapters: "rosette"
        case .streak3: "flame.fill"
        case .streak7: "calendar"
        case .streak30: "bolt.fill"
        case .longDay: "sun.max.fill"
        case .tenHours: "hourglass"
        case .nightOwl: "moon.stars.fill"
        case .earlyBird: "sunrise.fill"
        case .goalMet: "target"
        }
    }

    var tint: Color {
        switch self {
        case .streak3, .streak7, .streak30: .orange
        case .nightOwl: .indigo
        case .earlyBird, .longDay: .yellow
        case .goalMet: .red
        default: .green
        }
    }
}

// The queue of badges waiting to be celebrated, one popup at a time, over whatever it is placed on.
struct BadgeCelebrationLayer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let badge = model.services.badges.celebrating.first {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    BadgeCelebration(badge: badge) { model.services.badges.celebrating.removeFirst() }
                }
                .id(badge.rawValue)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.services.badges.celebrating.count)
    }
}

// A badge that was just earned, announced over whatever is on screen.
struct BadgeCelebration: View {
    let badge: Badge
    let dismiss: () -> Void
    @State private var shown = false

    var body: some View {
        VStack(spacing: 12) {
            Text("Badge earned").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Image(systemName: badge.symbol).font(.system(size: 56)).foregroundStyle(badge.tint.gradient)
                .symbolEffect(.bounce, value: shown)
            Text(badge.title).font(.title2.bold())
            Text(badge.hint).foregroundStyle(.secondary)
            Button("Nice") { dismiss() }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).padding(.top, 4)
        }
        .padding(28)
        .glassSurface(in: .rect(cornerRadius: 28, style: .continuous))
        .scaleEffect(shown ? 1 : 0.8).opacity(shown ? 1 : 0)
        .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.65)) { shown = true } }
        .sensoryFeedback(.success, trigger: shown)
    }
}
