/// How hard the app works. The snow drifts slowly, so battery comes first.
public enum Pace {
    /// 60 only while a window is moving; each frame also costs the system a full-screen composite.
    public static func framesPerSecond(quick: Bool) -> Float { quick ? 60 : 30 }

    /// Seconds of snow time for a frame that took `elapsed`.
    public static func step(elapsed: Double) -> Float { Float(min(max(elapsed, 0.001), 0.05)) }

    /// Just after a desktop switch: the overlay stays put while the windows slide, and the window list
    /// may not show a full-screen app yet.
    public static func isSwitching(secondsSinceSpaceChange: Double) -> Bool { secondsSinceSpaceChange < 0.4 }

    /// A screen that was covered stays without snow until it has been open this long. Leaving a desktop
    /// moves its windows aside first, and snow drawn then would ride back in with it next time.
    public static func isStillCovered(secondsSinceCovered: Double) -> Bool { secondsSinceCovered < 0.6 }

    /// Five minutes without keyboard, mouse or trackpad: nobody is watching.
    public static func isAway(secondsSinceInput: Double) -> Bool { secondsSinceInput >= 300 }
}
