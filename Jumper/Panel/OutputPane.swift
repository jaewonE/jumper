import SwiftUI

/// What a run or `make` left behind: the AI's answer, the output lines
/// (click one to copy it), and any error.
///
/// A run may print 1 MB over tens of thousands of lines. Lines sit in a
/// lazy stack of fixed height, so only visible rows are built; each row
/// draws at most a few hundred characters and only the end of a long error
/// is drawn. Copying always takes the full text.
struct OutputPane: View {
    let output: OutputContent
    let selected: Int?
    let onCopy: (Int) -> Void
    /// Shown as "Open AI Settings" under an error a setting can fix.
    let onOpenSettings: (() -> Void)?

    static let shownLines = 10
    static let lineCharacterLimit = 400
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
        let rows = min(all.count, Self.shownLines)
        return ScrollViewReader { scroller in
            ScrollView(showsIndicators: all.count > Self.shownLines) {
                LazyVStack(spacing: Metrics.rowGap) {
                    ForEach(0..<all.count, id: \.self) { i in
                        CopyableLine(text: Self.clipped(all[i]), selected: i == selected)
                            .id(i)
                            .onTapGesture { onCopy(i) }
                    }
                }
            }
            .frame(height: Metrics.listHeight(rows: rows, rowHeight: Metrics.outputRow) - Metrics.gutter * 2)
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
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .frame(height: Metrics.outputRow)
            .background(selected ? RowHighlight() : nil)
            .padding(.horizontal, Metrics.gutter)
            .contentShape(Rectangle())
            .help(L("Click to copy"))
    }
}
