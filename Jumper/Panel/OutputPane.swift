import SwiftUI

/// What a run or `make` left behind: the AI's answer, the output lines
/// (click one to copy it), and any error.
///
/// Long lines wrap instead of truncating, and the list grows to fit up to
/// `Metrics.outputLimit` before scrolling. Large outputs switch to a fixed-
/// height lazy stack, each row caps display at 10,000 characters so a single
/// 1 MB line cannot freeze the window, and only the end of a long error is
/// drawn. Copying always takes the full text.
struct OutputPane: View {
    let output: OutputContent
    let selected: Int?
    let onCopy: (Int) -> Void
    /// Shown as "Open AI Settings" under an error a setting can fix.
    let onOpenSettings: (() -> Void)?

    static let lineCharacterLimit = 10_000
    static let errorCharacterLimit = 6000

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let answer = output.answer, !answer.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "sparkle").foregroundStyle(Color.accentColor)
                    Text(answer).font(.system(size: 13)).selectableParagraph()
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
            }
            if !output.lines.isEmpty { lines }
            if let error = output.error, !error.isEmpty {
                ScrollView {
                    Text(Self.ending(of: error))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Tint.launcherError)
                        .selectableParagraph()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                }
                .frame(maxHeight: 150)
                .fixedSize(horizontal: false, vertical: true)
                if let onOpenSettings {
                    Button(L("Open AI Settings"), action: onOpenSettings)
                        .controlSize(.small)
                        .padding(.horizontal, 20)
                }
            }
        }
        .padding(.vertical, Metrics.gutter)
    }

    private var lines: some View {
        let all = output.lines
        let count = all.count
        let minHeight = CGFloat(count) * Metrics.outputRow + CGFloat(max(0, count - 1)) * Metrics.rowGap
        let exceedsLimit = minHeight >= Metrics.outputLimit
        return ScrollViewReader { scroller in
            Group {
                if exceedsLimit {
                    ScrollView(showsIndicators: true) {
                        LazyVStack(spacing: Metrics.rowGap) {
                            ForEach(0..<count, id: \.self) { i in
                                CopyableLine(text: Self.clipped(all[i]), selected: i == selected)
                                    .id(i)
                                    .onTapGesture { onCopy(i) }
                            }
                        }
                    }
                    .frame(height: Metrics.outputLimit)
                } else {
                    ScrollView {
                        VStack(spacing: Metrics.rowGap) {
                            ForEach(0..<count, id: \.self) { i in
                                CopyableLine(text: Self.clipped(all[i]), selected: i == selected)
                                    .id(i)
                                    .onTapGesture { onCopy(i) }
                            }
                        }
                    }
                    .frame(maxHeight: Metrics.outputLimit)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .onChange(of: selected) { _, row in
                if let row { scroller.scrollTo(row) }
            }
        }
    }

    static func clipped(_ line: String) -> String {
        line.count <= lineCharacterLimit ? line : String(line.prefix(lineCharacterLimit)) + "…"
    }

    static func ending(of text: String) -> String {
        text.count <= errorCharacterLimit ? text : "…\n" + String(text.suffix(errorCharacterLimit))
    }
}

private struct CopyableLine: View {
    let text: String
    let selected: Bool

    var body: some View {
        Text(text.isEmpty ? " " : text)
            .font(.system(size: 13, design: .monospaced))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minHeight: Metrics.outputRow)
            .background(selected ? RowHighlight() : nil)
            .padding(.horizontal, Metrics.gutter)
            .contentShape(Rectangle())
            .help(L("Click to copy"))
    }
}
