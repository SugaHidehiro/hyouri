import Foundation

public enum DiaryExport {
    public struct Diary: Sendable {
        public let day: Date
        public let original: String
        public let reversed: String?

        public init(day: Date, original: String, reversed: String?) {
            self.day = day
            self.original = original
            self.reversed = reversed
        }
    }

    public static func markdown(_ diaries: [Diary], timeZone: TimeZone) -> String {
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.calendar = Calendar(identifier: .gregorian)
        date.timeZone = timeZone
        date.dateFormat = "yyyy-MM-dd"

        return diaries.sorted { $0.day < $1.day }.map { diary in
            var section = "# \(date.string(from: diary.day))\n\n\(diary.original)"
            if let reversed = diary.reversed, !reversed.isEmpty {
                section += "\n\n## 裏返った日記\n\n\(reversed)"
            }
            return section
        }.joined(separator: "\n\n")
    }
}
