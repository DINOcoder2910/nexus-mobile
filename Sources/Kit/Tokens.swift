// Written by nexus desktop/tools/tokens.mjs from design/tokens.json: change the tokens there (or in Parts › Tokens on the
// laptop), never here. The laptop's kit.css is written from the same file, so the two devices can't drift apart.
import CoreGraphics

/// Nexus's design tokens: colours as light and dark hex (Theme.dynamic makes the Color), sizes in points, motion in seconds.
enum Tok {
    // MARK: color
    /// the page
    static let page = (light: "#FFFFFF", dark: "#101010")
    /// a resting surface: a card, the sidebar
    static let rests = (light: "#F6F6F3", dark: "#181818")
    /// hover, chips, a control's fill
    static let hover = (light: "#EDEDE9", dark: "#212121")
    /// selected, pressed
    static let selected = (light: "#E2E2DD", dark: "#2B2B2B")
    /// the one line, where a line is needed
    static let line = (light: "#E7E7E2", dark: "#272727")
    /// a board's paper
    static let paper = (light: "#FFFFFF", dark: "#191A1F")
    /// words
    static let ink = (light: "#1C1C1A", dark: "#EDEDEA")
    /// second words: a date, a count
    static let muted = (light: "#5F5F58", dark: "#A3A39D")
    /// third words; 4.5:1 on s1
    static let faint = (light: "#6C6C65", dark: "#8B8B85")
    static let accent = (light: "#0F7A49", dark: "#4FD28F")
    /// the accent under the pointer
    static let accentHover = (light: "#0C6B3F", dark: "#6ADDA2")
    /// words on the accent
    static let onAccent = (light: "#FFFFFF", dark: "#08130D")
    /// a done unit's or a chip's background
    static let accentWash = (light: "#EAF4EE", dark: "#15201A")
    /// the edition's first colour: its mark and name
    static let brand = (light: "#0F7A49", dark: "#4FD28F")
    /// the edition's second colour
    static let brand2 = (light: "#3B5BDB", dark: "#9FB1FF")
    static let claude = (light: "#3B5BDB", dark: "#9FB1FF")
    static let claudeTint = (light: "#E8EDFB", dark: "#1C2040")
    static let late = (light: "#B3261E", dark: "#F2A09A")
    static let lateWash = (light: "#FBECEA", dark: "#3A1E1C")
    static let warn = (light: "#8A5600", dark: "#E8B35C")
    static let warnWash = (light: "#FBF1DF", dark: "#352A14")
    /// the key date
    static let key = (light: "#AA6F00", dark: "#F0BE5A")
    static let soon = (light: "#9A5600", dark: "#E8A95C")
    static let planned = (light: "#007F43", dark: "#73CE95")
    // MARK: space
    static let spaceXS: CGFloat = 4
    static let spaceS: CGFloat = 6
    static let spaceM: CGFloat = 8
    static let spaceL: CGFloat = 12
    static let spaceXL: CGFloat = 16
    static let space2XL: CGFloat = 24
    // MARK: radius
    /// cards, panels, sheets
    static let surfaceRadius: CGFloat = 14
    /// buttons, fields, segmented controls
    static let controlRadius: CGFloat = 10
    /// menus and popovers
    static let menuRadius: CGFloat = 12
    /// chips
    static let chipRadius: CGFloat = 8
    // MARK: motion
    /// the one spring: a tick, a press, a card settling
    static let spring = (response: 0.42, damping: 0.8)
    /// a press, a hover, a small change of state
    static let snap = (response: 0.28, damping: 0.82)
    /// a panel, a new row, a menu
    static let durStandard: Double = 0.18
    /// a page-sized move; rare
    static let durSlow: Double = 0.28
    /// the unit of a slow ambient drift (a backdrop's glows): calc(var(--dur-ambient) * 19)
    static let durAmbient: Double = 1
}
