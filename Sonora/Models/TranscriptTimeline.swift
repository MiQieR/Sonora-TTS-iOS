import Foundation

/// 单个朗读文段及其在整段音频中的归一化时间区间 [startFraction, endFraction]
struct TranscriptSegment: Identifiable, Equatable, Hashable {
    let id: Int
    let text: String
    /// 归一化起始位置 [0.0, 1.0)
    let startFraction: Double
    /// 归一化结束位置 (0.0, 1.0]
    let endFraction: Double
}

/// 原文段落与音频播放进度的双向加权映射模型（一次性预计算，避免播放期每 100ms 重复切词）
struct TranscriptTimeline: Equatable {
    let segments: [TranscriptSegment]

    init(text: String) {
        let rawParagraphs = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let normalized = rawParagraphs.isEmpty ? [text.trimmingCharacters(in: .whitespacesAndNewlines)] : rawParagraphs
        let nonEmpty = normalized.filter { !$0.isEmpty }

        guard !nonEmpty.isEmpty else {
            self.segments = []
            return
        }

        let weights = nonEmpty.enumerated().map { idx, paragraph in
            Self.readingWeight(for: paragraph, isLast: idx == nonEmpty.count - 1)
        }
        let totalWeight = max(1.0, weights.reduce(0, +))

        var cursor = 0.0
        var built: [TranscriptSegment] = []
        built.reserveCapacity(nonEmpty.count)

        for (index, paragraph) in nonEmpty.enumerated() {
            let start = cursor / totalWeight
            cursor += weights[index]
            let end = index == nonEmpty.count - 1 ? 1.0 : min(1.0, cursor / totalWeight)
            built.append(TranscriptSegment(
                id: index,
                text: paragraph,
                startFraction: start,
                endFraction: end
            ))
        }
        self.segments = built
    }

    /// 根据当前播放进度返回对应文段索引
    func segmentIndex(at time: TimeInterval, duration: TimeInterval) -> Int? {
        guard !segments.isEmpty, duration > 0 else { return nil }
        let progress = min(1.0, max(0.0, time / duration))
        for segment in segments {
            if progress < segment.endFraction {
                return segment.id
            }
        }
        return segments.last?.id
    }

    /// 计算点击某文段时应跳转的起始播放时间（秒）
    func startTime(forSegmentIndex index: Int, duration: TimeInterval) -> TimeInterval {
        guard segments.indices.contains(index), duration > 0 else { return 0 }
        let raw = segments[index].startFraction * duration
        return min(max(0, raw), max(0, duration - 0.1))
    }

    private static let inlineTagRegex = try? NSRegularExpression(pattern: "<[a-zA-Z][a-zA-Z\\- ]{0,24}>")

    /// 结合正文字符、标点停顿与内联语音标记计算更贴合真实语速的朗读权重
    private static func readingWeight(for paragraph: String, isLast: Bool) -> Double {
        var working = paragraph
        var bonus = 0.0

        // 统计 Gemini 3.8 内联停顿与语音事件标记（它们不按字面字母朗读，而是占用固定停顿时长）
        let knownTagWeights: [String: Double] = [
            "<long pause>": 8.0,
            "<short pause>": 4.0,
            "<laugh>": 3.5,
            "<cackle>": 3.5,
            "<yawn>": 3.5,
            "<sigh>": 3.0,
            "<heavy breath>": 2.5,
            "<breath>": 2.0,
        ]
        if let regex = Self.inlineTagRegex {
            let nsWorking = working as NSString
            let matches = regex.matches(in: working, range: NSRange(location: 0, length: nsWorking.length))
            if !matches.isEmpty {
                for match in matches {
                    let rawTag = nsWorking.substring(with: match.range).lowercased()
                    bonus += knownTagWeights[rawTag] ?? 2.5
                }
                working = regex.stringByReplacingMatches(
                    in: working,
                    range: NSRange(location: 0, length: nsWorking.length),
                    withTemplate: ""
                )
            }
        }

        let strongPunctuation: Set<Character> = ["。", "！", "？", "!", "?"]
        let softPunctuation: Set<Character> = ["，", ",", "；", ";", "、", "：", ":"]

        var weight = bonus
        for ch in working {
            if ch.isWhitespace {
                weight += 0.25
            } else if strongPunctuation.contains(ch) {
                weight += 2.4
            } else if softPunctuation.contains(ch) {
                weight += 1.2
            } else if ch.isASCII && ch.isLetter {
                // 英文单词平均每个字母耗时比单个汉字短
                weight += 0.35
            } else {
                weight += 1.0
            }
        }

        // 段落之间自然换气停顿
        if !isLast {
            weight += 2.5
        }
        return max(1.0, weight)
    }
}
