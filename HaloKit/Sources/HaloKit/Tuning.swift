import Foundation

/// Every number Halo is tuned by, in one place (STANDARDS.md). Values marked *(starting value)* in FEATURES.md live here.
public enum Tuning {
    // MARK: Preview (F-01, F-02)

    /// Default size of the video in the menu bar panel, in points.
    public static let panelVideoSize = CGSize(width: 360, height: 240)
    /// Smallest and largest panel width when resizing it.
    public static let panelWidthRange: ClosedRange<CGFloat> = 280...720
    /// Points of width that one ⌘+ or ⌘− adds or takes away, on the panel and the mirror.
    public static let sizeStep: CGFloat = 40
    /// How far in from the panel's edges a drag resizes it, and the size of the corner areas.
    public static let resizeEdge: CGFloat = 6
    public static let resizeCorner: CGFloat = 16
    /// Seconds without the pointer before the control strip fades out.
    public static let controlsFadeDelay: TimeInterval = 2
    /// Default seconds the camera keeps running after the preview closes (F-02 stay warm).
    public static let defaultStayWarm: TimeInterval = 30
    /// The stay-warm choices offered in Settings, in seconds. 0 means off.
    public static let stayWarmChoices: [TimeInterval] = [0, 10, 30, 120]

    // MARK: Checks (F-08, F-09)

    /// Size the camera scales frames to for checks. Small on purpose: checks never touch full frames.
    public static let checkFrameSize = CGSize(width: 160, height: 90)
    /// Frames per second the checks look at.
    public static let checksPerSecond: Double = 2
    /// Seconds a framing or light problem must last before its hint shows.
    public static let hintDelay: TimeInterval = 1
    /// Face height (share of the picture) above which you are too close, and below which too far.
    public static let faceTooBig: CGFloat = 0.62
    public static let faceTooSmall: CGFloat = 0.16
    /// Where the eyes should sit, from the bottom (the upper third line), and how far off is fine.
    public static let eyeLine: CGFloat = 2.0 / 3.0
    public static let eyeLineSlack: CGFloat = 0.1
    /// How far the face's centre may sit from the middle before "Move left" or "Move right".
    public static let centreSlack: CGFloat = 0.14
    /// Face (or picture) brightness below which it is too dark, 0...1.
    public static let tooDark: Double = 0.22
    /// Background brighter than the face by this much means light behind you.
    public static let backlitGap: Double = 0.28
    /// Difference between the face's halves, as a share of its brightness, that counts as uneven.
    public static let unevenShare: Double = 0.45
    /// A mic level at or below this (dBFS) is digital silence, not a quiet room.
    public static let micSilenceFloor: Float = -100
    /// Seconds of digital silence before "This mic hears nothing".
    public static let micSilentSeconds: TimeInterval = 5

    // MARK: Zoom (F-05)

    public static let zoomRange: ClosedRange<CGFloat> = 1...5
    /// Zoom reached by double-clicking a spot.
    public static let doubleClickZoom: CGFloat = 3
    /// Past this zoom the camera switches to its largest format so close-ups stay sharp.
    public static let sharpFormatZoom: CGFloat = 1.5
    /// Each + or − key press multiplies or divides zoom by this.
    public static let zoomStep: CGFloat = 1.25

    // MARK: Mirror window and ring light (F-03, F-06, F-19)

    /// Starting size of the mirror window's video.
    public static let mirrorVideoSize = CGSize(width: 320, height: 214)
    /// Smallest mirror window video width or circle diameter.
    public static let mirrorMinWidth: CGFloat = 160
    /// Dropped this close to a screen corner, the mirror window snaps into it.
    public static let snapDistance: CGFloat = 32
    /// Gap kept between a snapped mirror window and the screen edges.
    public static let snapMargin: CGFloat = 16
    /// Height of a drawer that grows out under the video (ring light, zoom, compare).
    public static let drawerHeight: CGFloat = 64
    /// Ring light glow: the outer share of the band at full light, and how far in (as a share of the band) it fades to nothing.
    public static let ringSolidShare: CGFloat = 0.45
    public static let ringReachShare: CGFloat = 1.25
    /// Default ring light warmth, 0 cool to 1 warm.
    public static let defaultRingWarmth: Double = 0.6
    /// Default strength of the snapshot over the live picture in compare overlay.
    public static let defaultCompareOpacity: Double = 0.5

    // MARK: Capture (F-20 to F-23)

    public static let maxClipSeconds: TimeInterval = 5 * 60
    public static let clipWarningSeconds: TimeInterval = 4 * 60 + 30
    public static let maxGIFSeconds: TimeInterval = 20
    public static let gifWidth: CGFloat = 640
    public static let gifFPS: Double = 15
    public static let keyFrameRange: ClosedRange<Int> = 4...8
    public static let keyFrameMaxWidth: CGFloat = 1280

    /// Width of each Settings section (F-14).
    public static let settingsWidth: CGFloat = 540

    // MARK: Capture tray (F-13, F-20 to F-23)

    /// Cards kept in the tray; the oldest goes when another arrives.
    public static let trayMaxItems = 5
    /// Gap between the tray window and the screen's bottom right corner (the cards add their shadow room).
    public static let trayMargin: CGFloat = 2
    public static let trayCardWidth: CGFloat = 220
    /// A card playing, trimming or showing its transcript.
    public static let trayExpandedWidth: CGFloat = 380

    // MARK: Agents (F-24)

    public static let agentActivityDays = 7
    public static let agentRecordingGrant: TimeInterval = 10 * 60
}
