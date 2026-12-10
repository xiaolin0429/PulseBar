import SwiftUI

struct LightweightTrendPlot: View {
    let series: [TrendSeries]
    let filledSeriesID: String?

    init(series: [TrendSeries], filledSeriesID: String? = nil) {
        self.series = series
        self.filledSeriesID = filledSeriesID
    }

    var body: some View {
        GeometryReader { proxy in
            let rect = CGRect(origin: .zero, size: proxy.size)
            ZStack {
                TrendGridShape()
                    .stroke(.separator.opacity(0.35), lineWidth: 0.5)

                ForEach(series) { item in
                    if item.samples.count == 1, let sample = item.samples.first {
                        Circle()
                            .fill(item.color)
                            .frame(width: 3.5, height: 3.5)
                            .position(trendPosition(sample, in: rect))
                    } else {
                        if item.id == filledSeriesID {
                            TrendAreaShape(samples: item.samples)
                                .fill(item.color.opacity(0.12))
                        }
                        TrendLineShape(samples: item.samples)
                            .stroke(
                                item.color,
                                style: StrokeStyle(
                                    lineWidth: 1.6,
                                    lineCap: .round,
                                    lineJoin: .round
                                )
                            )
                    }
                }
            }
        }
    }
}

struct TrendAxisLabels: View {
    let top: String
    let middle: String
    let bottom: String

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(top)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(middle)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(bottom)
                .lineLimit(1)
        }
        .font(.system(size: 9))
        .foregroundStyle(.tertiary)
        .monospacedDigit()
        .frame(width: 36, alignment: .trailing)
    }
}

struct TrendLegendItem: View {
    let name: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(name)
                .foregroundStyle(.secondary)
        }
    }
}

struct TrendSeries: Identifiable {
    let id: String
    let color: Color
    let samples: [TrendSample]
}

private struct TrendLineShape: Shape {
    let samples: [TrendSample]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = samples.first else { return path }
        path.move(to: trendPosition(first, in: rect))
        for sample in samples.dropFirst() {
            path.addLine(to: trendPosition(sample, in: rect))
        }
        return path
    }
}

private struct TrendAreaShape: Shape {
    let samples: [TrendSample]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard samples.count > 1,
              let first = samples.first,
              let last = samples.last else {
            return path
        }
        path.move(to: CGPoint(x: rect.minX + rect.width * first.x, y: rect.maxY))
        path.addLine(to: trendPosition(first, in: rect))
        for sample in samples.dropFirst() {
            path.addLine(to: trendPosition(sample, in: rect))
        }
        path.addLine(to: CGPoint(x: rect.minX + rect.width * last.x, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct TrendGridShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for ratio in [0.0, 0.5, 1.0] {
            let y = rect.minY + rect.height * ratio
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return path
    }
}

private func trendPosition(_ sample: TrendSample, in rect: CGRect) -> CGPoint {
    CGPoint(
        x: rect.minX + rect.width * sample.x,
        y: rect.maxY - rect.height * sample.y
    )
}
