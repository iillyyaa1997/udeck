import SwiftUI
import UDeckCore

// The rows of a window of details, as the operator chose them for a chat's
// context (12-06, Q292–Q295, page 18f): a big figure, slim actions with the
// one best now, a chart that grows to its limit, facts as tiles.

/// A `figure` row: «65%» big, «645k из 1M» after it.
struct FigureRow: View {
    let figure: CardFigure
    let theme: DeckTheme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(figure.text).font(.system(size: theme.textSize * 1.9, weight: .bold)).monospacedDigit()
                .foregroundStyle(theme.text)
            if let note = figure.note {
                Text(note).font(theme.smallFont).foregroundStyle(theme.muted)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("row.figure")
    }
}

/// An `actions` row: a slim line each in one box — a sign in a tinted square,
/// what it is, when it is for on the right; the one best now blue, with its
/// tag. A click sends `press` with its id.
struct ActionRows: View {
    let actions: CardActions
    let theme: DeckTheme
    let send: (ResidentEvent) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(actions.items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Rectangle().fill(theme.text.opacity(0.07)).frame(height: 1) }
                Button { send(.press(id: item.id)) } label: { line(item) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("row.action.\(item.id)")
                    .accessibilityValue(item.now == true ? (item.tag ?? "now") : "")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.text.opacity(0.1), lineWidth: 1))
    }

    private func line(_ item: CardActionItem) -> some View {
        let now = item.now == true
        let tint = item.tone.map { SoftTones.color($0, theme) } ?? theme.muted
        return HStack(spacing: 8) {
            if let mark = item.mark {
                Text(mark).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 18, height: 18)
                    .background(RoundedRectangle(cornerRadius: 5).fill(tint.opacity(0.2)))
            }
            Text(item.text).font(theme.bodyFont).foregroundStyle(theme.text).lineLimit(1)
            if now, let tag = item.tag {
                Text(tag).font(.system(size: max(9, theme.textSize - 3), weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill(GroupTile.blue))
                    .fixedSize()
            }
            Spacer(minLength: 6)
            if let note = item.note {
                Text(note).font(theme.smallFont).foregroundStyle(theme.muted).lineLimit(1)
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(now ? GroupTile.blue.opacity(0.22) : Color.clear)
        .contentShape(Rectangle())
    }
}

/// A `facts` row: tiles two to a line — a small label, the value, a word
/// under it.
struct FactTiles: View {
    let facts: CardFacts
    let theme: DeckTheme

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(Array(facts.items.enumerated()), id: \.offset) { _, fact in
                VStack(alignment: .leading, spacing: 2) {
                    Text(fact.label).font(.system(size: max(9, theme.textSize - 3), weight: .semibold))
                        .foregroundStyle(theme.dim).textCase(.uppercase).tracking(0.4).lineLimit(1)
                    Text(fact.value).font(theme.bodyFont.weight(.semibold))
                        .foregroundStyle(fact.tone.map { SoftTones.color($0, theme) } ?? theme.text).lineLimit(1)
                    if let note = fact.note {
                        Text(note).font(theme.smallFont).foregroundStyle(theme.muted).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 62, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 10).fill(theme.text.opacity(0.03)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.text.opacity(0.08), lineWidth: 1))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("row.fact")
            }
        }
    }
}

/// A `spark` drawn as an area (`style: area`): how a measure grew, a line with
/// its area under it; its `limit` a dashed line across with its words; its
/// `forecast` dotted from the last value to the right edge, its words by it.
struct AreaSpark: View {
    let spark: SparkRow
    let theme: DeckTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                let size = geometry.size
                let values = spark.values
                let top = max(spark.top ?? 0, values.max() ?? 0, spark.limit?.value ?? 0, spark.forecast?.value ?? 0, 0.0001)
                // The values take the left part when a forecast goes on to the right edge.
                let span = spark.forecast == nil ? size.width : size.width * 0.78
                let step = values.count > 1 ? span / CGFloat(values.count - 1) : 0
                let point = { (index: Int, value: Double) in
                    CGPoint(x: CGFloat(index) * step, y: size.height * (1 - CGFloat(value / top)))
                }
                let line = Path { path in
                    for (index, value) in values.enumerated() {
                        index == 0 ? path.move(to: point(index, value)) : path.addLine(to: point(index, value))
                    }
                }
                let area = Path { path in
                    guard !values.isEmpty else { return }
                    path.move(to: CGPoint(x: 0, y: size.height))
                    for (index, value) in values.enumerated() { path.addLine(to: point(index, value)) }
                    path.addLine(to: CGPoint(x: CGFloat(values.count - 1) * step, y: size.height))
                    path.closeSubpath()
                }
                ZStack(alignment: .topLeading) {
                    area.fill(LinearGradient(colors: [theme.accent.opacity(0.35), theme.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    line.stroke(theme.accent, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                    if let limit = spark.limit {
                        let y = size.height * (1 - CGFloat(limit.value / top))
                        Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }
                            .stroke(theme.muted.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        if let text = limit.text {
                            Text(text).font(.system(size: max(9, theme.textSize - 3))).foregroundStyle(SoftTones.color(.warn, theme))
                                .offset(x: 0, y: max(0, y - 13))
                        }
                    }
                    if let last = values.last {
                        let from = point(values.count - 1, last)
                        // White, ringed in the line's colour: seen on a light panel as on a dark one.
                        Circle().fill(Color.white).overlay(Circle().strokeBorder(theme.accent, lineWidth: 1.2))
                            .frame(width: 6, height: 6).position(from)
                        if let forecast = spark.forecast {
                            let to = CGPoint(x: size.width - 3, y: size.height * (1 - CGFloat(forecast.value / top)))
                            Path { $0.move(to: from); $0.addLine(to: to) }
                                .stroke(SoftTones.color(.warn, theme), style: StrokeStyle(lineWidth: 1.4, dash: [2, 3]))
                            Circle().fill(SoftTones.color(.warn, theme)).frame(width: 6, height: 6).position(to)
                            if let text = forecast.text {
                                Text(text).font(.system(size: max(9, theme.textSize - 3))).foregroundStyle(SoftTones.color(.warn, theme))
                                    .fixedSize().position(x: (from.x + to.x) / 2 + 8, y: min(size.height - 6, (from.y + to.y) / 2 + 10))
                            }
                        }
                    }
                }
            }
            .frame(height: max(46, theme.gridRowHeight * 1.2))
            if let caption = spark.caption {
                Text(caption).font(theme.smallFont).foregroundStyle(theme.dim)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("row.spark.area")
    }
}
