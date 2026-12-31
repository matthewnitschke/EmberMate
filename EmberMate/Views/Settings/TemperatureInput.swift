//
//  TemperatureInput.swift
//  EmberMate
//
//  Created by Matthew Nitschke on 1/26/25.
//

import Foundation
import SwiftUI

struct TemperatureInput: View {
    var temperatureUnit: TemperatureUnit
    @Binding var value: Double

    var body: some View {
        TextField(
            "Temperature",
            text: Binding(
                get: {
                    if temperatureUnit == .celcius {
                        String(format: "%.0f", value)
                    } else {
                        String(format: "%.0f", (value * 9/5) + 32)
                    }
                },
                set: {
                    guard let doubleValue = Double($0) else { return }
                    if temperatureUnit == .celcius {
                        value = doubleValue
                    } else {
                        value = (doubleValue - 32) * 5/9
                    }
                }
            )
        )
            .labelsHidden()
            .multilineTextAlignment(.trailing)
        
    }
}
