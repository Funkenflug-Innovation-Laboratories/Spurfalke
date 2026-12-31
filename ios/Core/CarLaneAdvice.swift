import Foundation

struct CarLaneAdvice: Equatable {
    struct Lane: Equatable {
        let symbols: String
        let recommended: Bool
    }
    let exit: String?
    var arrows: [Lane] = []
    var fast = false
    static let empty = CarLaneAdvice(exit: nil)

    /// RouteRibbon thresholds. Estimated progress may show the road sign
    /// but can never suggest a lane change.
    func visible(metres: Double, gap: Double, accuracy: Double, estimated: Bool) -> Self {
        guard metres >= 0, metres.rounded() <= 2000, (0..<30).contains(gap) else { return .empty }
        guard !estimated, gap < 15, accuracy > 0, accuracy <= 15,
              metres.rounded() <= (fast ? 800 : 250) else { return Self(exit: exit) }
        return self
    }

    var accessibilityLabel: String {
        let numbers = arrows.indices.filter { arrows[$0].recommended }.map { String($0 + 1) }
        let title = numbers.count == 1 ? "Empfohlene Spur" : "Empfohlene Spuren"
        return "\(title) von links \(numbers.joined(separator: " und ")) von \(arrows.count)"
    }

    struct Action {
        let excluded, explicitExit, partial: Bool
        let direction, preferred: String
        private let number: String?

        // MapKit's text follows the system language. If an instruction has no
        // unambiguous direction, leave the lane row blank.
        init(_ text: String) {
            let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
            let tokens = Set(words)
            excluded = !tokens.isDisjoint(with: ["kreisverkehr", "roundabout", "zwischenziel", "ziel", "destination"])
            explicitExit = tokens.contains("ausfahrt") || tokens.contains("exit")
            number = Self.exitNumber(words)
            let slight = tokens.contains("leicht") || tokens.contains("slight")
            partial = explicitExit || slight
            let left = tokens.contains("links") || tokens.contains("left")
            let right = tokens.contains("rechts") || tokens.contains("right")
            let reverse = tokens.contains("wenden") || (tokens.contains("u") && tokens.contains("turn"))
            let straight = tokens.contains("geradeaus") || tokens.contains("straight")
            let sharp = tokens.contains("scharf") || tokens.contains("sharp")
            let keep = tokens.contains("halten") || tokens.contains("keep")
            if reverse && !straight {
                direction = "reverse"
                preferred = "reverse"
            } else if straight && !left && !right {
                direction = "through"
                preferred = "through"
            } else if left != right && !straight && !reverse {
                let side = left ? "left" : "right"
                direction = side
                preferred = sharp ? "sharp_" + side : (explicitExit || slight || keep ? "slight_" + side : side)
            } else {
                direction = ""
                preferred = ""
            }
        }

        private static func exitNumber(_ words: [Substring]) -> String? {
            guard let i = words.firstIndex(where: { $0 == "ausfahrt" || $0 == "exit" }),
                  i + 1 < words.count, words[i + 1].first?.isNumber == true else { return nil }
            return String(words[i + 1])
        }

        func consistent(with sign: String) -> Bool {
            guard let number, let reference = Self.exitNumber(sign.lowercased().split { !$0.isLetter && !$0.isNumber })
            else { return true }
            return number == reference
        }
    }

    // Unknown or unsupported OSM options invalidate the complete display.
    // The dot is reserved for an unmarked lane at a confirmed outgoing ramp.
    private static let icons = [
        "left": "←", "sharp_left": "←", "right": "→", "sharp_right": "→",
        "slight_left": "↖", "merge_to_left": "↖", "slight_right": "↗", "merge_to_right": "↗",
        "through": "↑", "reverse": "↶"
    ]

    static func arrows(_ raw: String, action: Action, ramp: Bool) -> [Lane] {
        guard !action.excluded, !action.direction.isEmpty, raw.utf8.count <= 160 else { return [] }
        let lanes = raw.split(separator: "|", omittingEmptySubsequences: false)
        guard (2...8).contains(lanes.count) else { return [] }
        let choices = lanes.map { $0.split(separator: ";", omittingEmptySubsequences: false).map(String.init) }
        let side = action.direction
        let options = Set(choices.joined()).intersection([side, "slight_" + side, "sharp_" + side])
        let target = options.contains(action.preferred) ? action.preferred : side
        guard options.contains(action.preferred) || options == [side] else { return [] }
        var result = [Lane]()
        for (i, parts) in choices.enumerated() {
            if (lanes[i].isEmpty || lanes[i] == "none") && ramp && action.partial {
                result.append(Lane(symbols: "·", recommended: false))
                continue
            }
            var symbols = ""
            for option in parts {
                guard let icon = icons[option] else { return [] }
                symbols += icon
            }
            guard !symbols.isEmpty else { return [] }
            result.append(Lane(symbols: symbols, recommended: parts.contains(target)))
        }
        return result
    }
}
