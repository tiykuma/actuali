import SwiftUI

/// How a category looks in the grid until an icon is picked for it
/// (`AccountIconCustomizationStore`): one its name suggests, in a color that
/// tells it from its neighbors.
enum CategoryAppearance {
    /// Colors chosen here, by category id. Only on this device: what syncs
    /// with the budget has no color for a category.
    static let colorsKey = "categoryColors"

    static let colors: [(name: String, color: Color)] = [
        ("red", .red), ("orange", .orange), ("yellow", .yellow), ("green", .green), ("mint", .mint), ("teal", .teal),
        ("blue", .blue), ("indigo", .indigo), ("purple", .purple), ("pink", .pink), ("brown", .brown), ("gray", .gray),
    ]

    static func color(named name: String) -> Color {
        colors.first { $0.name == name }?.color ?? .accentColor
    }

    static func chosenColors(_ data: Data) -> [String: String] {
        (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    static func choosing(_ color: String, for categoryId: String, in data: Data) -> Data {
        var chosen = chosenColors(data)
        chosen[categoryId] = color
        return (try? JSONEncoder().encode(chosen)) ?? data
    }

    /// An emoji the user starts the name with already is its icon.
    static func emoji(in name: String) -> String? {
        name.first.map(String.init).flatMap { IconChoice.isEmoji($0) ? $0 : nil }
    }

    static func nameWithoutEmoji(_ name: String) -> String {
        guard emoji(in: name) != nil else { return name }
        let rest = name.dropFirst().trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? name : rest
    }

    /// The icon a name suggests, the same one every time.
    static func suggested(for name: String) -> (symbol: String, color: String) {
        let words = " " + String(VietnameseText.fold(name)).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        if let match = byName.first(where: { $0.words.contains { words.contains(" \($0) ") } }) {
            return (match.symbol, match.color)
        }
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return ("tag.fill", colors[sum % colors.count].name)
    }

    /// First match wins, so the narrower words come first. Accents are off.
    private static let byName: [(words: [String], symbol: String, color: String)] = [
        (["dien thoai", "phone", "mobile"], "iphone", "gray"),
        (["may tinh", "dien tu", "cong nghe", "electronics", "computer", "tech"], "laptopcomputer", "gray"),
        (["nha khoa", "rang", "dentist", "dental"], "mouth.fill", "teal"),
        (["xe buyt", "di lai", "di chuyen", "transport", "transportation", "transit", "bus"], "bus.fill", "blue"),
        (["ca phe", "cafe", "coffee", "tra sua", "tra da", "tea", "do uong", "drinks"], "cup.and.saucer.fill", "brown"),
        (["di cho", "sieu thi", "tap hoa", "groceries", "grocery", "supermarket"], "cart.fill", "green"),
        (["houseware", "cleaning", "don dep", "do gia dung", "gia dung"], "bubbles.and.sparkles.fill", "teal"),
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
        (["nguoi yeu", "hen ho", "date", "dates", "dating", "outings"], "heart.fill", "pink"),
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
}
