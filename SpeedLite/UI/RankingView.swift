import SwiftUI

final class RankingModel: ObservableObject {
    enum State { case waiting, ready, failed }
    enum Sort: String, CaseIterable {
        case total = "应用排行", up = "上行", down = "下行"
        func value(_ rate: Rate) -> Double {
            switch self {
            case .total: rate.total
            case .up: rate.up
            case .down: rate.down
            }
        }
    }

    static let width: CGFloat = 372
    static let rowHeight: CGFloat = 40
    static let topHeight: CGFloat = 178
    @Published var history = [Rate]()
    @Published var rows = [AppUsage]()
    @Published var state = State.waiting
    @Published var sort = Sort.total
    @Published private(set) var slots = 3
    private var recentCounts = [Int]()
    var size: CGSize {
        CGSize(width: Self.width, height: Self.topHeight + CGFloat(slots) * Self.rowHeight + 12)
    }

    var sorted: [AppUsage] {
        rows.sorted {
            let lhs = sort.value($0.rate), rhs = sort.value($1.rate)
            return lhs == rhs ? $0.id < $1.id : lhs > rhs
        }
    }

    func record(_ rate: Rate) {
        if history.count >= 30 { history.removeFirst() }
        history.append(rate)
    }

    func adjustHeight(for count: Int) -> Bool {
        // Grow immediately and reclaim unused space after four quiet samples.
        recentCounts.append(count)
        if recentCounts.count > 4 { recentCounts.removeFirst() }
        let next = max(3, min(7, recentCounts.max() ?? 0))
        guard next != slots else { return false }
        slots = next
        return true
    }

    func reset() {
        recentCounts.removeAll()
        state = .waiting
        rows = []
        slots = 3
    }
}

struct RankingView: View {
    @ObservedObject var model: RankingModel
    let settings: () -> Void
    @State private var hoveringSettings = false
    private var up: Color { Color(nsColor: Palette.up) }
    private var down: Color { Color(nsColor: Palette.down) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("网络活动").font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Button(action: settings) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(hoveringSettings ? 1 : 0.72))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(.white.opacity(hoveringSettings ? 0.12 : 0)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("显示设置")
                    .help("显示设置")
                    .onHover { hoveringSettings = $0 }
                    .padding(.trailing, -4)
                }
                .frame(height: 44)
                .padding(.top, 4)

                HStack(spacing: 28) {
                    Metric(title: "上行", symbol: "arrow.up", color: up, values: model.history.map(\.up))
                    Metric(title: "下行", symbol: "arrow.down", color: down, values: model.history.map(\.down))
                }
                .frame(height: 86)
                .padding(.bottom, 10)
                Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
                HStack(spacing: 0) {
                    ForEach(RankingModel.Sort.allCases, id: \.self) { order in
                        column(order)
                    }
                }
                .frame(height: 33)
            }
            .padding(.horizontal, 18)
            .frame(height: RankingModel.topHeight)

            if model.rows.isEmpty {
                placeholder.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(model.sorted) { item in
                            row(item)
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .scrollBounceBehaviorIfAvailable()
            }
        }
        .padding(.bottom, 12)
        .frame(width: model.size.width, height: model.size.height)
        .background(LinearGradient(colors: [Color(white: 0.12).opacity(0.53), Color(white: 0.055).opacity(0.64)],
                                   startPoint: .top, endPoint: .bottom))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private func column(_ order: RankingModel.Sort) -> some View {
        let selected = model.sort == order
        let first = order == .total
        return Button {
            model.sort = order
        } label: {
            HStack(spacing: 4) {
                if !first { Spacer(minLength: 0) }
                if selected && !first { chevron }
                Text(order.rawValue).font(.system(size: 11.5, weight: .medium))
                if first && selected { chevron }
                if first { Spacer(minLength: 0) }
            }
            .foregroundStyle(.white.opacity(selected ? 0.8 : 0.56))
            .frame(height: 30)
            .frame(width: first ? nil : 83)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(first ? "按上行和下行合计排序" : "按\(order.rawValue)速度排序")
    }

    private var chevron: some View {
        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
    }

    private func row(_ item: AppUsage) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 9) {
                if let icon = item.icon {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: 25, height: 25)
                } else {
                    Image(systemName: "gearshape.2.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 23, height: 23)
                        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                        .frame(width: 25, height: 25)
                }
                Text(item.name).font(.system(size: 13, weight: .medium))
                    .lineLimit(1).truncationMode(.tail).help(item.name)
                Spacer(minLength: 4)
            }
            speed(item.rate.up)
            speed(item.rate.down)
        }
        .frame(height: RankingModel.rowHeight)
        .accessibilityElement(children: .combine)
    }

    private func speed(_ value: Double) -> some View {
        let text = SpeedText(value)
        return HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(text.value).font(.system(size: 12.5, weight: .medium).monospacedDigit())
            Text(text.unit).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.64))
        }
        .opacity(value == 0 ? 0.46 : 1)
        .frame(width: 83, alignment: .trailing)
    }

    @ViewBuilder private var placeholder: some View {
        VStack(spacing: 10) {
            switch model.state {
            case .waiting:
                ProgressView().controlSize(.small)
                Text("正在统计应用流量…")
            case .ready:
                Image(systemName: "waveform.path").font(.title2)
                Text("当前没有应用在传输数据")
            case .failed:
                Image(systemName: "exclamationmark.triangle").font(.title2)
                Text("无法读取应用流量，请重新展开试试")
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.white.opacity(0.62))
    }
}

private struct Metric: View {
    let title: String
    let symbol: String
    let color: Color
    let values: [Double]

    var body: some View {
        let speed = SpeedText(values.last ?? 0)
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                Text(title).font(.system(size: 12, weight: .medium))
            }.foregroundStyle(color)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(speed.value).font(.system(size: 23, weight: .semibold, design: .rounded).monospacedDigit())
                Text(speed.unit).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            }
            Sparkline(values: values, color: color).frame(height: 29)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        Canvas { context, size in
            let peak = max(values.max() ?? 0, 1000)
            let floor = size.height - 3
            let step = (size.width - 5) / 29
            let samples = Array(repeating: 0.0, count: max(0, 30 - values.count)) + values
            var path = Path()
            var last = CGPoint(x: 1, y: floor)
            for (index, value) in samples.enumerated() {
                let point = CGPoint(x: 1 + CGFloat(index) * step, y: floor - value / peak * (floor - 3))
                if index == 0 { path.move(to: point) }
                else {
                    path.addCurve(to: point, control1: CGPoint(x: last.x + step * 0.45, y: last.y),
                                  control2: CGPoint(x: point.x - step * 0.45, y: point.y))
                }
                last = point
            }
            var area = path
            area.addLine(to: CGPoint(x: last.x, y: size.height))
            area.addLine(to: CGPoint(x: 1, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.28), color.opacity(0.015)]),
                                                        startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(path, with: .color(color), lineWidth: 1.55)
            context.fill(Path(ellipseIn: CGRect(x: last.x - 2.4, y: last.y - 2.4, width: 4.8, height: 4.8)),
                         with: .color(color))
        }
    }
}

private extension View {
    @ViewBuilder func scrollBounceBehaviorIfAvailable() -> some View {
        if #available(macOS 13.3, *) { scrollBounceBehavior(.basedOnSize) }
        else { self }
    }
}
