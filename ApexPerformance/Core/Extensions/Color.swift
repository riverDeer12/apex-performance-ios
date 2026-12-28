//
//  Color.swift
//  ApexPerformance
//
//  Created by Milan Trbojevic on 24.12.2025..
//

import Foundation

import SwiftUI
import UIKit

extension Color {
    /// The app's one blue: sky blue #3A98E4, lighter #5CB5F5 in dark mode
    /// (same as ApexAccent). Blue text on it should be at least semibold.
    static let apexMainColor = Color("ApexMainColor")
    /// The blue as in light mode, for colors that must not change with the
    /// appearance, like the worked muscles on the body map.
    static let apexMainBlue = Color(red: 0x3A / 255, green: 0x98 / 255, blue: 0xE4 / 255)
    /// The blue for text and icons on light surfaces. In light mode #3A98E4
    /// is only 3.1:1 on white, so text uses a darker #1C6AAE (5.6:1 on white,
    /// 5:1 on the warm background). Dark mode keeps #5CB5F5. Fills (buttons,
    /// own chat bubbles, selected slots) keep apexMainColor.
    static let apexAccentText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x5C / 255, green: 0xB5 / 255, blue: 0xF5 / 255, alpha: 1)
            : UIColor(red: 0x1C / 255, green: 0x6A / 255, blue: 0xAE / 255, alpha: 1)
    })
}
