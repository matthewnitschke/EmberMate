//
//  SnowfallView.swift
//  EmberMate
//
//  Created by Matthew Nitschke on 12/13/25.
//

import Foundation
import SwiftUI

/// A lightweight, non-interactive snowfall animation intended to be layered over the main UI.
struct SnowfallView: View {
    private struct Flake {
        let x: Double              // Horizontal position, 0...1
        let speed: Double          // Screens per second
        let driftAmplitude: Double // Horizontal sway, as a fraction of the width
        let driftSpeed: Double
        let phase: Double
        let radius: Double
        let opacity: Double
    }

    // Generated once so the flakes don't jump around when the view is recreated
    private static let flakes: [Flake] = (0..<70).map { _ in
        Flake(
            x: .random(in: 0...1),
            speed: .random(in: 0.04...0.12),
            driftAmplitude: .random(in: 0.005...0.03),
            driftSpeed: .random(in: 0.2...0.8),
            phase: .random(in: 0...1),
            radius: .random(in: 1.5...4),
            opacity: .random(in: 0.35...0.9)
        )
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate

                for flake in Self.flakes {
                    let progress = (time * flake.speed + flake.phase)
                        .truncatingRemainder(dividingBy: 1)
                    let x = (flake.x + sin(time * flake.driftSpeed + flake.phase * 2 * .pi) * flake.driftAmplitude) * size.width
                    let y = progress * (size.height + 20) - 10
                    let rect = CGRect(x: x, y: y, width: flake.radius, height: flake.radius)

                    context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(flake.opacity)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}
