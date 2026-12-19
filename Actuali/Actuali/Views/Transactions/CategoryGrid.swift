import SwiftUI

/// A category's icon: the one picked for it, the emoji its name starts with,
/// or one suggested by its name.
struct CategoryIconView: View {
    let category: Category
    var size: CGFloat = 44
    @AppStorage(CategoryIcons.key) private var savedIcons = Data()

    var body: some View {
        let saved = CategoryIcons.load(savedIcons)[category.id]
        let icon = saved ?? CategoryIcons.suggested(for: category.name)
        let color = CategoryIcons.color(named: icon.color)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(color.opacity(0.18))
            if saved == nil, let emoji = CategoryIcons.emoji(in: category.name) {
                Text(verbatim: emoji).font(.system(size: size * 0.5))
            } else {
                Image(systemName: icon.symbol)
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(color)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Every category at hand, four to a row, scrolling in a frame of its own so
/// the rest of the form stays in reach.
struct CategoryGrid: View {
    @EnvironmentObject private var budgetStore: BudgetStore
    @Binding var selectedCategoryId: String?
    let isIncome: Bool
    let onPick: () -> Void

    @State private var frequentIds: [String] = []
    @State private var changingIcon: Category?
    @ScaledMetric(relativeTo: .caption) private var rowHeight = 84.0
    private static let columns = 4

    private struct Block: Identifiable {
        let id: String
        let title: String
        let categories: [Category]
    }

    private var blocks: [Block] {
        let groups = budgetStore.categoryGroups.filter { !$0.hidden && $0.isIncome == isIncome }.compactMap { group -> Block? in
            let categories = group.categories.filter { !$0.hidden }
            return categories.isEmpty ? nil : Block(id: group.id, title: group.name, categories: categories)
        }
        let all = groups.flatMap(\.categories)
        let frequent = frequentIds.compactMap { id in all.first { $0.id == id } }.prefix(Self.columns)
        // Without more than fits in the frame, a shortcut row only repeats it.
        guard !frequent.isEmpty, all.count > Self.columns * 3 else { return groups }
        return [Block(id: "frequent", title: String(localized: "Frequent"), categories: Array(frequent))] + groups
    }

    var body: some View {
        let blocks = blocks
        let rows = blocks.reduce(0) { $0 + ($1.categories.count + Self.columns - 1) / Self.columns }
        let height = Double(rows) * rowHeight + Double(blocks.count) * 30
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(blocks) { block in
                    Text(verbatim: block.title)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: Self.columns),
                        spacing: 4
                    ) {
                        ForEach(block.categories) { category in
                            cell(category, in: block)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        // The half row says there is more below.
        .frame(height: min(height + 8, rowHeight * 3.5 + 30))
        .task(id: isIncome) {
            frequentIds = await budgetStore.frequentCategoryIds()
        }
        .sheet(item: $changingIcon) { category in
            CategoryIconPicker(category: category)
        }
        .accessibilityIdentifier("categoryGrid")
    }

    private func cell(_ category: Category, in block: Block) -> some View {
        let isSelected = category.id == selectedCategoryId
        return Button {
            selectedCategoryId = isSelected ? nil : category.id
            onPick()
        } label: {
            VStack(spacing: 4) {
                CategoryIconView(category: category)
                Text(verbatim: CategoryIcons.nameWithoutEmoji(category.name))
                    .font(.caption)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.85)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(
                isSelected ? Color.accentColor.opacity(0.2) : .clear,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("categoryGrid.\(block.id).\(category.id)")
        .contextMenu {
            Button(String(localized: "Change Icon"), systemImage: "paintpalette") {
                changingIcon = category
            }
        }
    }
}

/// The form's category choices: the grid, and under it the one suggestion.
/// Suggestions are only ever offered, never filled in.
struct CategoryChoices: View {
    @EnvironmentObject private var budgetStore: BudgetStore
    @Binding var selectedCategoryId: String?
    let isIncome: Bool
    let payee: String
    let notes: String
    /// Already worked out from something this form doesn't show, like a photo.
    let givenSuggestionId: String?
    let onPick: () -> Void

    @State private var foundSuggestionId: String?

    private struct Input: Equatable {
        let payee: String
        let notes: String
        let isIncome: Bool
        let isOpen: Bool
    }

    private var suggestion: Category? {
        guard selectedCategoryId == nil, let id = givenSuggestionId ?? foundSuggestionId else { return nil }
        return budgetStore.categoryGroups.flatMap(\.categories).first { $0.id == id && $0.isIncome == isIncome }
    }

    var body: some View {
        let input = Input(payee: payee, notes: notes, isIncome: isIncome, isOpen: selectedCategoryId == nil)
        CategoryGrid(selectedCategoryId: $selectedCategoryId, isIncome: isIncome, onPick: onPick)
            .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
            .task(id: input) {
                guard input.isOpen, givenSuggestionId == nil else { return }
                // Typing restarts this; only a pause is worth asking about.
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                let found = await budgetStore.suggestedCategory(payee: payee, notes: notes, isIncome: isIncome)
                guard !Task.isCancelled else { return }
                foundSuggestionId = found?.id
            }
        if let suggestion {
            Button {
                selectedCategoryId = suggestion.id
                onPick()
            } label: {
                CategorySuggestionLabel(category: suggestion)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addTransaction.suggestion")
        }
    }
}

struct CategorySuggestionLabel: View {
    let category: Category

    var body: some View {
        Label {
            Text("Suggested category: \(category.name)")
        } icon: {
            Image(systemName: "lightbulb")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Picks a category's icon and its color.
struct CategoryIconPicker: View {
    let category: Category
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CategoryIcons.key) private var savedIcons = Data()
    @State private var searchText = ""

    private var icon: CategoryIcon {
        CategoryIcons.load(savedIcons)[category.id] ?? CategoryIcons.suggested(for: category.name)
    }

    private func save(_ icon: CategoryIcon?) {
        savedIcons = CategoryIcons.setting(icon, for: category.id, in: savedIcons)
    }

    var body: some View {
        let icon = icon
        let found = CategoryIcons.available(matching: searchText)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    VStack(spacing: 8) {
                        CategoryIconView(category: category, size: 64)
                        Text(verbatim: category.name).font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    colorRow(icon)
                    ForEach(found, id: \.group.id) { entry in
                        Text(entry.group.title)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                        symbolGrid(entry.symbols, icon: icon)
                    }
                    if found.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                    }
                }
                .padding()
            }
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search icons"))
            .navigationTitle(String(localized: "Change Icon"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Reset")) { save(nil) }
                        .disabled(CategoryIcons.load(savedIcons)[category.id] == nil)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) { dismiss() }
                }
            }
        }
    }

    private func colorRow(_ icon: CategoryIcon) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40))], spacing: 8) {
            ForEach(CategoryIcons.colors, id: \.name) { entry in
                Button {
                    save(CategoryIcon(symbol: icon.symbol, color: entry.name))
                } label: {
                    Circle()
                        .fill(entry.color)
                        .frame(width: 30, height: 30)
                        .padding(4)
                        .overlay {
                            if entry.name == icon.color {
                                Circle().strokeBorder(.primary, lineWidth: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(entry.color.accessibilityName))
                .accessibilityAddTraits(entry.name == icon.color ? .isSelected : [])
            }
        }
    }

    private func symbolGrid(_ symbols: [String], icon: CategoryIcon) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))], spacing: 8) {
            ForEach(symbols, id: \.self) { symbol in
                Button {
                    save(CategoryIcon(symbol: symbol, color: icon.color))
                } label: {
                    Image(systemName: symbol)
                        .font(.title3)
                        .foregroundStyle(CategoryIcons.color(named: icon.color))
                        .frame(width: 48, height: 48)
                        .background(
                            CategoryIcons.color(named: icon.color).opacity(symbol == icon.symbol ? 0.35 : 0.12),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(symbol == icon.symbol ? .isSelected : [])
            }
        }
    }
}

private extension Color {
    var accessibilityName: String {
        UIColor(self).accessibilityName
    }
}
