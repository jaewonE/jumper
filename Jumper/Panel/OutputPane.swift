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
    let maxHeight: CGFloat
    let onCopy: (Int) -> Void
    /// Shown as "Open AI Settings" under an error a setting can fix.
    let onOpenSettings: (() -> Void)?
    /// Shown as a notice on top when the script lacked Full Disk Access.
    var onAllowAccess: (() -> Void)? = nil

    private static let noticeHeight: CGFloat = 56

    static let lineCharacterLimit = 10_000
    static let errorCharacterLimit = 6000

    private var innerHeight: CGFloat {
        max(0, maxHeight - Metrics.gutter * 2 - (onAllowAccess != nil ? Self.noticeHeight : 0))
    }

    private var hasAnswer: Bool { !(output.answer ?? "").isEmpty }
    private var hasError: Bool { !(output.error ?? "").isEmpty }

    private var errorLimit: CGFloat {
        let button = onOpenSettings != nil ? CGFloat(32) : 0
        if !output.lines.isEmpty {
            return min(150, max(60, innerHeight / 3 - button))
        }
        let answer = hasAnswer ? CGFloat(56) : 0
        return min(150, max(60, innerHeight - answer - button))
    }

    private var linesLimit: CGFloat {
        var budget = innerHeight
        if hasAnswer { budget -= 56 }
        if hasError {
            budget -= errorLimit + 8 + (onOpenSettings != nil ? 32 : 0)
        }
        return min(Metrics.outputLimit, max(Metrics.outputMinLimit, budget))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let onAllowAccess {
                FullDiskAccessNotice(allow: onAllowAccess).padding(.horizontal, 16)
            }
            if let answer = output.answer, !answer.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "sparkle").foregroundStyle(Color.accentColor)
                    Text(answer).font(.system(size: 13)).selectableParagraph()
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
            }
            if !output.lines.isEmpty {
                lines
            } else if let empty = output.emptyMessage, !empty.isEmpty, !hasError {
                Text(empty)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
            }
            if let error = output.error, !error.isEmpty {
                ScrollView {
                    Text(Self.ending(of: error))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Tint.launcherError)
                        .selectableParagraph()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                }
                .frame(maxHeight: errorLimit)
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
        let limit = linesLimit
        let minHeight = CGFloat(count) * Metrics.outputRow + CGFloat(max(0, count - 1)) * Metrics.rowGap
        let exceedsLimit = minHeight >= limit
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
                    .frame(height: limit)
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
                    .frame(maxHeight: limit)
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
