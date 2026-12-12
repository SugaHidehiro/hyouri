public enum DiaryDiff {
    public enum Segment: Equatable {
        case same(String)
        case added(String)
        case removed(String)
    }

    public static func segments(original: String, reversed: String) -> [Segment] {
        let source = Array(original)
        let target = Array(reversed)
        // The table stores the LCS length for each pair of suffixes.
        var lengths = Array(
            repeating: Array(repeating: 0, count: target.count + 1),
            count: source.count + 1
        )
        for i in source.indices.reversed() {
            for j in target.indices.reversed() {
                lengths[i][j] = source[i] == target[j]
                    ? 1 + lengths[i + 1][j + 1]
                    : max(lengths[i + 1][j], lengths[i][j + 1])
            }
        }

        var result: [Segment] = []
        var removed = ""
        var added = ""
        var i = 0
        var j = 0

        func appendChanges() {
            if !removed.isEmpty { result.append(.removed(removed)) }
            if !added.isEmpty { result.append(.added(added)) }
            removed = ""
            added = ""
        }

        while i < source.count || j < target.count {
            if i < source.count, j < target.count, source[i] == target[j] {
                let start = i
                repeat {
                    i += 1
                    j += 1
                } while i < source.count && j < target.count && source[i] == target[j]

                let common = source[start..<i]
                if common.count <= 2, !removed.isEmpty || !added.isEmpty,
                   i < source.count || j < target.count {
                    removed.append(contentsOf: common)
                    added.append(contentsOf: common)
                } else {
                    appendChanges()
                    result.append(.same(String(common)))
                }
            } else if i < source.count, j == target.count || lengths[i + 1][j] >= lengths[i][j + 1] {
                // Prefer removing a source character when the LCS lengths tie.
                removed.append(source[i])
                i += 1
            } else {
                added.append(target[j])
                j += 1
            }
        }
        appendChanges()
        return result
    }
}
