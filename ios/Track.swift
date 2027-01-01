//
//  Track.swift
//  Lotify
//
//  Created by Junaid JAved on 01/01/2027.
//


import SwiftData

// One row per song on the iPhone. The audio stays in a file; this holds only its name, title and position.
@Model final class Track {
    var fileName: String = ""   // e.g. UDVtMYqUAyw.m4a (never changes)
    var title: String = ""      // what you see, and can rename
    var order: Int = 0          // position in the list

    init(fileName: String, title: String, order: Int) {
        self.fileName = fileName
        self.title = title
        self.order = order
    }
}