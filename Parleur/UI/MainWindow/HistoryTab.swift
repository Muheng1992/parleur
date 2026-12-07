import SwiftUI
import AppKit

struct HistoryTab: View {
    @EnvironmentObject private var history: HistoryStore
    @State private var query: String = ""
    @State private var filterTag: String? = nil
    @State private var expandedId: UUID? = nil

    private var filteredRecords: [TranslationRecord] {
        // Failures are noise from a product POV — empty target text + an
        // error string the user can't act on. Surface only successful
        // translations.
        history.search(query: query, targetTag: filterTag)
            .filter { $0.isSuccess }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(HT.Colors.line)
            content
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: HT.Space.s4) {
            VStack(alignment: .leading, spacing: HT.Space.s2) {
                Text("History")
                    .htFont(.largeTitle)
                    .foregroundStyle(HT.Colors.fg)
                Text("Everything Parleur has shown you in another language. Stored on this Mac — never synced.")
                    .htFont(.body)
                    .foregroundStyle(HT.Colors.fg2)
            }

            HStack(spacing: HT.Space.s2) {
                HTTextField(text: $query, placeholder: String(localized: "Search recent activity"), size: .medium)
                    .frame(maxWidth: 320)

                Picker("", selection: $filterTag) {
                    Text("All languages").tag(String?.none)
                    ForEach(LanguageCatalog.allTags, id: \.self) { tag in
                        Text(LanguageCatalog.displayName(for: tag)).tag(String?.some(tag))
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 220)

                Spacer()

                InlineConfirmButton(
                    confirmLabel: "Confirm clear all",
                    cancelLabel: "Cancel",
                    role: .destructive,
                    onConfirm: { history.clearAll() }
                ) {
                    Text("Clear all")
                }
                .disabled(history.records.isEmpty)
            }
        }
        .padding(.horizontal, HT.Space.s6)
        .padding(.vertical, HT.Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if filteredRecords.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: HT.Space.s2) {
                    ForEach(filteredRecords) { record in
                        row(for: record)
                    }
                }
                .padding(.horizontal, HT.Space.s6)
                .padding(.vertical, HT.Space.s4)
                .frame(maxWidth: 920, alignment: .topLeading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - Empty state

    @ViewBuilder
    private var emptyState: some View {
        let allEmpty = history.records.isEmpty
        VStack(spacing: HT.Space.s4) {
            Spacer()
            ZStack {
                Circle()
                    .fill(HT.Colors.accentSoft)
                    .frame(width: 96, height: 96)
                Image(systemName: allEmpty ? "clock.arrow.circlepath" : "magnifyingglass")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(HT.Colors.accent)
            }
            VStack(spacing: HT.Space.s2) {
                Text(allEmpty ? "Nothing here yet" : "No matches")
                    .htFont(.title2)
                    .foregroundStyle(HT.Colors.fg)
                Text(allEmpty
                     ? "Press ⌘⇧T anywhere, or hold ⌃⌥ and hover a paragraph. Your activity will appear here."
                     : "Try a different search term or clear the language filter.")
                    .htFont(.body)
                    .foregroundStyle(HT.Colors.fg2)
                    .lineSpacing(HT.Typography.body.lineSpacing)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Row

    @ViewBuilder
    private func row(for record: TranslationRecord) -> some View {
        let isExpanded = expandedId == record.id
        HTCard(padding: HT.Space.s3, radius: HT.Radius.r3) {
            VStack(alignment: .leading, spacing: HT.Space.s2) {
                HStack(spacing: HT.Space.s2) {
                    modeCapsule(for: record)
                    HTCapsule(text: record.targetTag, tone: .neutral)
                    Text(Self.timestampFormatter.string(from: record.timestamp))
                        .htFont(.caption)
                        .foregroundStyle(HT.Colors.fg3)
                    Spacer()
                }

                if isExpanded {
                    expandedBody(record)
                } else {
                    Text(record.sourceText)
                        .htFont(.body)
                        .foregroundStyle(HT.Colors.fg)
                        .lineLimit(2)
                    Text(record.targetText.isEmpty ? (record.errorMessage ?? "") : record.targetText)
                        .htFont(.body)
                        .foregroundStyle(HT.Colors.fg2)
                        .lineLimit(2)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.15)) {
                expandedId = isExpanded ? nil : record.id
            }
        }
    }

    @ViewBuilder
    private func expandedBody(_ record: TranslationRecord) -> some View {
        VStack(alignment: .leading, spacing: HT.Space.s3) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Source")
                    .htFont(.caption)
                    .foregroundStyle(HT.Colors.fg3)
                Text(record.sourceText)
                    .htFont(.body)
                    .foregroundStyle(HT.Colors.fg)
                    .textSelection(.enabled)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Result")
                    .htFont(.caption)
                    .foregroundStyle(HT.Colors.fg3)
                Text(record.targetText.isEmpty ? (record.errorMessage ?? "(no output)") : record.targetText)
                    .htFont(.body)
                    .foregroundStyle(HT.Colors.fg)
                    .textSelection(.enabled)
            }
            HStack(spacing: HT.Space.s2) {
                HTButton.normal("Copy original", size: .small) {
                    Self.copyToPasteboard(record.sourceText)
                }
                HTButton.normal("Copy result", size: .small,
                                disabled: record.targetText.isEmpty) {
                    Self.copyToPasteboard(record.targetText)
                }
                Spacer()
                HTButton.ghost("Delete", icon: "trash", size: .small) {
                    history.delete(id: record.id)
                }
            }
            .padding(.top, HT.Space.s1)
        }
    }

    @ViewBuilder
    private func modeCapsule(for record: TranslationRecord) -> some View {
        if record.isHover {
            HTCapsule(text: "Hover", tone: .accent)
        } else if record.mode == "write" {
            HTCapsule(text: "Write", tone: .info)
        }
    }

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    private static func copyToPasteboard(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}
