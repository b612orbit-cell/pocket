import SwiftUI
import WidgetKit

struct AwakeEntry: TimelineEntry { let date: Date; let state: AwakeState }

struct AwakeProvider: TimelineProvider {
    func placeholder(in context: Context) -> AwakeEntry { Words.reload(); return AwakeEntry(date: .now, state: AwakeState()) }
    func getSnapshot(in context: Context, completion: @escaping (AwakeEntry) -> Void) {
        Words.reload()
        completion(AwakeEntry(date: .now, state: context.isPreview ? AwakeState(on: true, until: .now + 3600) : .read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<AwakeEntry>) -> Void) {
        Words.reload()
        let s = AwakeState.read()
        var entries = [AwakeEntry(date: .now, state: s)]
        if let u = s.until { entries.append(AwakeEntry(date: u, state: AwakeState())) }
        completion(Timeline(entries: entries, policy: s.on ? .after(min(s.until ?? .distantFuture, .now + 1800)) : .never))
    }
}

#if !TESTING
@main
#endif
struct PocketWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "local.pocket.awake", provider: AwakeProvider()) { WidgetEntry(entry: $0) }
            .configurationDisplayName("Pocket")
            .description("Keep your Mac awake and grab text. Never shows what you copied.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
struct WidgetEntry: View {
    @Environment(\.widgetFamily) private var family
    let entry: AwakeEntry
    var body: some View { WidgetFace(state: entry.state, wide: family != .systemSmall).spoken().containerBackground(for: .widget) { WidgetFace.background } }
}

struct WidgetFace: View {
    let state: AwakeState
    let wide: Bool
    static var background: some View { LinearGradient(colors: [Theme.widgetTop, Theme.background], startPoint: .top, endPoint: .bottom) }

    var body: some View {
        if wide {
            HStack(spacing: 16) {
                status.frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 7) {
                    if state.on { button(L("Turn Off"), "power", .off, filled: true) } else {
                        HStack(spacing: 7) { button(L("1 hr"), nil, .hour, filled: true); button(L("2 hr"), nil, .twoHours, filled: true) }
                    }
                    button(L("Grab Text"), "text.viewfinder", .grab)
                    button(L("Open Pocket"), "tray.full", .open)
                }
                .frame(width: 142)
            }
        } else {
            // 작은 위젯은 전체가 버튼 하나다.
            status.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .widgetURL((state.on ? WidgetAction.off : .hour).url)
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                PocketMark(size: 40).widgetAccentable()
                Spacer(minLength: 0)
                Image(systemName: state.on ? "cup.and.saucer.fill" : "cup.and.saucer").font(.system(size: 15, weight: .medium))
                    .foregroundStyle(state.on ? Theme.accentText : Theme.dim).accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            Text(state.on ? "Awake" : "Keep Awake").font(.system(size: 12, weight: .semibold)).foregroundStyle(state.on ? Theme.accentText : Theme.dim)
            Group {
                if let u = state.until { Text("Until \(u.clock)") } else { Text(state.on ? "No end time" : "Off") }
            }
            .font(.system(size: 19, weight: .bold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
            if !wide {
                Text(state.on ? "Click to turn off" : "Click for 1 hour").font(.system(size: 11)).foregroundStyle(Theme.dim).padding(.top, 2)
            }
        }
    }

    private func button(_ title: String, _ symbol: String?, _ action: WidgetAction, filled: Bool = false) -> some View {
        Link(destination: action.url) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 15) }
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: 34)
            .foregroundStyle(filled ? Theme.ink : Theme.text)
            .background(filled ? Theme.accent : Theme.text.opacity(0.08), in: Capsule())
        }
        .accessibilityLabel(filled && action != .off ? L("Keep awake for \(title)") : title)
    }
}
