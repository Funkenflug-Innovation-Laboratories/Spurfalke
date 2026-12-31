import SwiftUI

/// The same signs and VoiceOver information appear on the map and in Navi.
struct CarRouteRibbon: View {
    let progress: Double?
    let signs: CarLaneAdvice

    var body: some View {
        VStack(spacing: 4) {
            if let progress {
                ProgressView(value: progress).progressViewStyle(.linear).tint(CarStyle.green)
                    .accessibilityLabel("Streckenfortschritt").accessibilityIdentifier("route-progress")
            }
            if let exit = signs.exit {
                Text(exit).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.73)
                    .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(Color(red: 0.03, green: 0.32, blue: 0.65), in: RoundedRectangle(cornerRadius: 7))
                    .accessibilityIdentifier("route-exit")
            }
            if !signs.arrows.isEmpty {
                HStack(spacing: 2) {
                    ForEach(signs.arrows.indices, id: \.self) { i in
                        let lane = signs.arrows[i]
                        if i > 0 { Rectangle().fill(CarStyle.border).frame(width: 1, height: 21) }
                        Text(lane.symbols).font(.title2.weight(lane.recommended ? .heavy : .regular))
                            .lineLimit(1).minimumScaleFactor(0.48)
                            .foregroundStyle(lane.recommended ? CarStyle.green : CarStyle.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 3)
                            .overlay(alignment: .bottom) {
                                if lane.recommended {
                                    Capsule().fill(CarStyle.green).frame(height: 3).padding(.horizontal, 3)
                                }
                            }
                    }
                }
                .padding(4).background(CarStyle.night, in: RoundedRectangle(cornerRadius: 7))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(signs.accessibilityLabel).accessibilityIdentifier("route-lanes")
            }
        }
    }
}
