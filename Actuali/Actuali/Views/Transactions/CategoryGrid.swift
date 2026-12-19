import SwiftUI

/// A category's icon: the one picked for it, the emoji its name starts with,
/// or one its name suggests.
struct CategoryTile: View {
    @EnvironmentObject private var budgetStore: BudgetStore
    let category: Category
    var size: CGFloat = 44
    @ObservedObject private var icons = AccountIconCustomizationStore.shared
    @AppStorage(CategoryAppearance.colorsKey) private var colors = Data()

    var body: some View {
        let suggested = CategoryAppearance.suggested(for: category.name)
        let name = icons.categoryIcons(for: budgetStore.currentBudgetId)[category.id]
            ?? CategoryAppearance.emoji(in: category.name) ?? suggested.symbol
        let color = CategoryAppearance.color(
            named: CategoryAppearance.chosenColors(colors)[category.id] ?? suggested.color
        )
        CustomIcon(name: name, size: size * 0.45)
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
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
    @AppStorage(CategoryAppearance.colorsKey) private var colors = Data()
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
        .modifier(CategoryIconPicker(budgetID: budgetStore.currentBudgetId))
        .accessibilityIdentifier("categoryGrid")
    }

    private func cell(_ category: Category, in block: Block) -> some View {
        let isSelected = category.id == selectedCategoryId
        return Button {
            selectedCategoryId = isSelected ? nil : category.id
            onPick()
        } label: {
            VStack(spacing: 4) {
                CategoryTile(category: category)
                Text(verbatim: CategoryAppearance.nameWithoutEmoji(category.name))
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
            PickCategoryIconButton(id: category.id)
            Menu(String(localized: "Color"), systemImage: "circle.lefthalf.filled") {
                ForEach(CategoryAppearance.colors, id: \.name) { entry in
                    Button(entry.color.spokenName) {
                        colors = CategoryAppearance.choosing(entry.name, for: category.id, in: colors)
                    }
                }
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

private extension Color {
    /// The system's own name for it, in the user's language.
    var spokenName: String {
        UIColor(self).accessibilityName
    }
}
