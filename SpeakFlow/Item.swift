//
//  Item.swift
//  SpeakFlow
//
//  Created by Avik Mitra on 05/05/26.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
