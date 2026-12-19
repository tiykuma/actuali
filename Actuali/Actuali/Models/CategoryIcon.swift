import SwiftUI
import UIKit

/// The picture a category has in the grid. Actual stores none, so a choice
/// stays on this device and everything else gets one by its name.
struct CategoryIcon: Codable, Equatable, Sendable {
    var symbol: String
    /// A key of `CategoryIcons.colors`.
    var color: String
}

enum CategoryIcons {
    static let key = "categoryIcons"

    static let colors: [(name: String, color: Color)] = [
        ("red", .red), ("orange", .orange), ("yellow", .yellow), ("green", .green), ("mint", .mint), ("teal", .teal),
        ("blue", .blue), ("indigo", .indigo), ("purple", .purple), ("pink", .pink), ("brown", .brown), ("gray", .gray),
    ]

    static func color(named name: String) -> Color {
        colors.first { $0.name == name }?.color ?? .accentColor
    }

    static func load(_ data: Data) -> [String: CategoryIcon] {
        (try? JSONDecoder().decode([String: CategoryIcon].self, from: data)) ?? [:]
    }

    /// `data` with `icon` for the category, or without one for nil.
    static func setting(_ icon: CategoryIcon?, for categoryId: String, in data: Data) -> Data {
        var icons = load(data)
        icons[categoryId] = icon
        return (try? JSONEncoder().encode(icons)) ?? data
    }

    /// An emoji the user starts the name with already is its icon.
    static func emoji(in name: String) -> String? {
        guard let first = name.first, let scalar = first.unicodeScalars.first,
              scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && first.unicodeScalars.count > 1)
        else { return nil }
        return String(first)
    }

    static func nameWithoutEmoji(_ name: String) -> String {
        guard emoji(in: name) != nil else { return name }
        let rest = name.dropFirst().trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? name : rest
    }

    /// The icon a name suggests, the same one every time.
    static func suggested(for name: String) -> CategoryIcon {
        let words = " " + String(VietnameseText.fold(name)).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        if let match = byName.first(where: { $0.words.contains { words.contains(" \($0) ") } }) {
            return CategoryIcon(symbol: match.symbol, color: match.color)
        }
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return CategoryIcon(symbol: "tag.fill", color: colors[sum % colors.count].name)
    }

    /// First match wins, so the narrower words come first. Accents are off.
    private static let byName: [(words: [String], symbol: String, color: String)] = [
        (["dien thoai", "phone", "mobile"], "iphone", "gray"),
        (["may tinh", "dien tu", "cong nghe", "electronics", "computer", "tech"], "laptopcomputer", "gray"),
        (["nha khoa", "rang", "dentist", "dental"], "mouth.fill", "teal"),
        (["xe buyt", "di lai", "di chuyen", "transport", "transportation", "transit", "bus"], "bus.fill", "blue"),
        (["ca phe", "cafe", "coffee", "tra sua", "tra da", "tea", "do uong", "drinks"], "cup.and.saucer.fill", "brown"),
        (["di cho", "sieu thi", "tap hoa", "groceries", "grocery", "supermarket"], "cart.fill", "green"),
        (["an vat", "snack", "snacks", "banh"], "birthday.cake.fill", "pink"),
        (["an uong", "an ngoai", "an sang", "an trua", "an toi", "an", "food", "eating", "dining", "restaurant", "restaurants", "lunch", "dinner"], "fork.knife", "orange"),
        (["bia", "ruou", "nhau", "bar", "alcohol", "beer"], "wineglass.fill", "red"),
        (["xang", "xang xe", "gas", "fuel", "petrol"], "fuelpump.fill", "red"),
        (["gui xe", "parking"], "parkingsign.circle.fill", "blue"),
        (["xe may", "motorbike", "scooter"], "scooter", "teal"),
        (["xe", "o to", "car", "auto", "grab", "taxi"], "car.fill", "blue"),
        (["may bay", "ve may bay", "flight", "flights"], "airplane", "indigo"),
        (["du lich", "travel", "vacation", "trip", "holiday"], "suitcase.fill", "indigo"),
        (["tien dien", "dien", "electricity", "electric", "power"], "bolt.fill", "yellow"),
        (["tien nuoc", "nuoc", "water"], "drop.fill", "blue"),
        (["internet", "wifi", "mang"], "wifi", "teal"),
        (["tien nha", "thue nha", "tien tro", "phong tro", "nha", "nha cua", "rent", "mortgage", "housing", "home", "house"], "house.fill", "brown"),
        (["sua chua", "repair", "repairs", "maintenance"], "wrench.and.screwdriver.fill", "gray"),
        (["noi that", "furniture"], "sofa.fill", "brown"),
        (["hoa don", "bills", "bill", "utilities"], "doc.text.fill", "gray"),
        (["quan ao", "thoi trang", "clothes", "clothing", "fashion"], "tshirt.fill", "purple"),
        (["giay", "giay dep", "shoes"], "shoe.fill", "brown"),
        (["my pham", "lam dep", "beauty", "cosmetics", "skincare"], "sparkles", "pink"),
        (["cat toc", "toc", "hair", "haircut"], "scissors", "pink"),
        (["mua sam", "shopping"], "bag.fill", "pink"),
        (["thuoc", "pharmacy", "medicine"], "pills.fill", "mint"),
        (["y te", "suc khoe", "kham benh", "benh vien", "health", "medical", "doctor"], "cross.case.fill", "red"),
        (["gym", "the thao", "the duc", "sport", "sports", "fitness"], "dumbbell.fill", "green"),
        (["sach", "books", "book"], "books.vertical.fill", "brown"),
        (["hoc", "hoc phi", "giao duc", "hoc tap", "education", "school", "tuition", "course"], "graduationcap.fill", "indigo"),
        (["phat trien ban than", "phat trien", "self improvement"], "figure.mind.and.body", "mint"),
        (["phim", "xem phim", "movie", "movies", "cinema"], "popcorn.fill", "red"),
        (["game", "games", "tro choi"], "gamecontroller.fill", "purple"),
        (["am nhac", "nhac", "music", "concert"], "music.note", "pink"),
        (["giai tri", "huong thu", "di choi", "entertainment", "fun"], "party.popper.fill", "purple"),
        (["dang ky", "thue bao", "subscription", "subscriptions"], "arrow.triangle.2.circlepath", "indigo"),
        (["phan mem", "software", "app", "apps"], "app.badge.fill", "blue"),
        (["cho meo", "thu cung", "meo", "pet", "pets", "dog", "cat"], "pawprint.fill", "brown"),
        (["con cai", "con", "em be", "tre em", "kids", "children", "baby", "childcare"], "figure.and.child.holdinghands", "orange"),
        (["nguoi yeu", "hen ho", "date", "dating"], "heart.fill", "pink"),
        (["gia dinh", "bo me", "cha me", "family", "parents"], "figure.2.and.child.holdinghands", "orange"),
        (["ban be", "giao luu", "friends", "social"], "person.2.fill", "teal"),
        (["hieu hi", "dam cuoi", "cuoi", "wedding"], "envelope.open.fill", "red"),
        (["qua", "qua tang", "gift", "gifts"], "gift.fill", "red"),
        (["tu thien", "quyen gop", "charity", "donation", "donations", "giving"], "hands.sparkles.fill", "mint"),
        (["bao hiem", "insurance"], "shield.fill", "blue"),
        (["thue", "tax", "taxes"], "percent", "gray"),
        (["no", "tra no", "vay", "debt", "loan", "loans"], "creditcard.fill", "red"),
        (["ngan hang", "phi", "bank", "fee", "fees"], "building.columns.fill", "indigo"),
        (["dau tu", "chung khoan", "investment", "investments", "investing"], "chart.line.uptrend.xyaxis", "green"),
        (["tiet kiem", "quy", "savings", "saving", "emergency"], "banknote.fill", "green"),
        (["luong", "thu nhap", "salary", "income", "paycheck"], "dollarsign.circle.fill", "green"),
        (["thuong", "bonus"], "star.fill", "yellow"),
        (["so du dau", "starting balances"], "flag.checkered", "gray"),
        (["hoa", "flowers", "flower"], "camera.macro", "pink"),
        (["cong viec", "kinh doanh", "work", "business", "office"], "briefcase.fill", "brown"),
        (["giat ui", "giat", "laundry"], "washer.fill", "blue"),
        (["sinh hoat", "chung", "general", "misc", "khac", "other"], "square.grid.2x2.fill", "gray"),
    ]

    /// What the icon picker offers. SF Symbols can't be listed at run time, so
    /// this is a pick of those that suit spending. `words` are searched too.
    struct Group: Identifiable {
        let title: LocalizedStringResource
        let words: String
        let symbols: [String]
        var id: String { symbols[0] }
    }

    static let groups: [Group] = [
        Group(title: "Food & Drink", words: "food drink an uong ca phe tra bia", symbols: [
            "fork.knife", "fork.knife.circle.fill", "cup.and.saucer.fill", "mug.fill", "takeoutbag.and.cup.and.straw.fill", "wineglass.fill",
            "birthday.cake.fill", "carrot.fill", "fish.fill", "popcorn.fill", "waterbottle.fill", "frying.pan.fill", "cooktop.fill", "oven.fill",
            "refrigerator.fill", "microwave.fill", "cart.fill", "basket.fill", "storefront.fill",
        ]),
        Group(title: "Transport & Travel", words: "transport travel di lai xe du lich may bay", symbols: [
            "car.fill", "car.2.fill", "bolt.car.fill", "suv.side.fill", "truck.box.fill", "bus.fill", "tram.fill", "train.side.front.car",
            "cablecar.fill", "ferry.fill", "sailboat.fill", "airplane", "airplane.departure", "bicycle", "scooter", "motorcycle", "fuelpump.fill",
            "ev.charger.fill", "parkingsign.circle.fill", "road.lanes", "steeringwheel", "suitcase.fill", "suitcase.rolling.fill", "map.fill",
            "globe.asia.australia.fill", "beach.umbrella.fill", "tent.fill", "mountain.2.fill", "mappin.and.ellipse", "figure.walk",
        ]),
        Group(title: "Home & Bills", words: "home bills nha cua hoa don dien nuoc", symbols: [
            "house.fill", "building.2.fill", "building.fill", "key.fill", "door.left.hand.closed", "bed.double.fill", "sofa.fill", "chair.lounge.fill",
            "lamp.desk.fill", "lightbulb.fill", "bolt.fill", "drop.fill", "flame.fill", "wifi", "antenna.radiowaves.left.and.right", "phone.fill",
            "iphone", "tv.fill", "washer.fill", "dryer.fill", "dishwasher.fill", "shower.fill", "bathtub.fill", "toilet.fill", "sink.fill",
            "fan.fill", "air.conditioner.horizontal.fill", "trash.fill", "hammer.fill", "wrench.and.screwdriver.fill", "paintbrush.fill",
            "paintroller.fill", "doc.text.fill", "newspaper.fill", "shippingbox.fill",
        ]),
        Group(title: "Shopping & Style", words: "shopping style mua sam quan ao my pham lam dep", symbols: [
            "bag.fill", "handbag.fill", "tshirt.fill", "hanger", "shoe.fill", "shoe.2.fill", "hat.cap.fill", "eyeglasses", "sunglasses.fill",
            "crown.fill", "sparkles", "comb.fill", "scissors", "gift.fill", "tag.fill", "barcode", "creditcard.fill", "applewatch", "camera.macro",
        ]),
        Group(title: "Health & Sport", words: "health sport suc khoe y te the thao gym", symbols: [
            "heart.fill", "cross.case.fill", "cross.fill", "pills.fill", "syringe.fill", "stethoscope", "bandage.fill", "mouth.fill", "eye.fill",
            "brain.head.profile", "lungs.fill", "bed.double.circle.fill", "dumbbell.fill", "figure.run", "figure.yoga", "figure.mind.and.body",
            "figure.pool.swim", "figure.strengthtraining.traditional", "soccerball", "basketball.fill", "tennisball.fill", "volleyball.fill",
            "tennis.racket", "trophy.fill", "medal.fill",
        ]),
        Group(title: "Fun", words: "fun giai tri phim nhac game", symbols: [
            "gamecontroller.fill", "popcorn.circle.fill", "film.fill", "movieclapper.fill", "ticket.fill", "music.note", "music.mic", "guitars.fill",
            "pianokeys", "headphones", "theatermasks.fill", "party.popper.fill", "balloon.fill", "balloon.2.fill", "dice.fill", "puzzlepiece.fill",
            "camera.fill", "photo.fill", "paintpalette.fill", "play.rectangle.fill", "play.tv.fill", "fireworks",
        ]),
        Group(title: "People & Pets", words: "people pets gia dinh ban be con cai thu cung cho meo", symbols: [
            "person.fill", "person.2.fill", "person.3.fill", "figure.and.child.holdinghands", "figure.2.and.child.holdinghands", "figure.child",
            "stroller.fill", "teddybear.fill", "heart.circle.fill", "hands.sparkles.fill", "hands.clap.fill", "envelope.open.fill", "pawprint.fill",
            "dog.fill", "cat.fill", "bird.fill", "lizard.fill", "ladybug.fill",
        ]),
        Group(title: "Work & Study", words: "work study cong viec hoc giao duc", symbols: [
            "briefcase.fill", "case.fill", "graduationcap.fill", "book.fill", "books.vertical.fill", "book.closed.fill", "backpack.fill", "pencil",
            "pencil.and.ruler.fill", "ruler.fill", "folder.fill", "paperclip", "printer.fill", "laptopcomputer", "desktopcomputer", "keyboard.fill",
            "ipad", "externaldrive.fill", "app.badge.fill", "globe", "cube.fill", "lightbulb.max.fill", "wrench.adjustable.fill",
        ]),
        Group(title: "Money", words: "money tien ngan hang tiet kiem dau tu luong thue no", symbols: [
            "banknote.fill", "dollarsign.circle.fill", "dongsign.circle.fill", "building.columns.fill", "wallet.pass.fill", "wallet.bifold.fill",
            "chart.line.uptrend.xyaxis", "chart.pie.fill", "chart.bar.fill", "percent", "bitcoinsign.circle.fill", "shield.fill", "umbrella.fill",
            "lock.fill", "arrow.triangle.2.circlepath", "arrow.left.arrow.right", "calendar", "clock.fill", "hourglass", "target",
        ]),
        Group(title: "Other", words: "other khac chung", symbols: [
            "star.fill", "flag.fill", "flag.checkered", "bookmark.fill", "bell.fill", "leaf.fill", "tree.fill", "sun.max.fill", "moon.fill",
            "cloud.fill", "snowflake", "bubble.left.fill", "envelope.fill", "questionmark.circle.fill", "exclamationmark.triangle.fill",
            "ellipsis.circle.fill", "square.grid.2x2.fill", "circle.fill", "infinity",
        ]),
    ]

    /// The groups matching a search, without symbols this iOS doesn't have.
    @MainActor
    static func available(matching query: String) -> [(group: Group, symbols: [String])] {
        let query = String(VietnameseText.fold(query.trimmingCharacters(in: .whitespacesAndNewlines)))
        return groups.compactMap { group in
            let symbols = group.symbols.filter { symbol in
                (query.isEmpty || symbol.contains(query) || group.words.contains(query)) && UIImage(systemName: symbol) != nil
            }
            return symbols.isEmpty ? nil : (group, symbols)
        }
    }
}
