//
//  QuickTarget.swift
//  Grably
//

/// What a quick capture from the menu covers
enum QuickTarget: CaseIterable {
    case area
    case window
    case screen

    var label: String {
        switch self {
        case .area: "Area"
        case .window: "Window"
        case .screen: "Screen"
        }
    }

    var icon: String {
        switch self {
        case .area: "rectangle.dashed"
        case .window: "macwindow"
        case .screen: "display"
        }
    }
}
