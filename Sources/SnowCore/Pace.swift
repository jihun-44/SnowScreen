/// How hard the app works. The snow drifts slowly, so battery comes first.
public enum Pace {
    /// 60 only while a window is moving; each frame also costs the system a full-screen composite.
    public static func framesPerSecond(quick: Bool) -> Float { quick ? 60 : 30 }

    /// Seconds of snow time for a frame that took `elapsed`.
    public static func step(elapsed: Double) -> Float { Float(min(max(elapsed, 0.001), 0.05)) }

    /// Five minutes without keyboard, mouse or trackpad: nobody is watching.
    public static func isAway(secondsSinceInput: Double) -> Bool { secondsSinceInput >= 300 }
}
