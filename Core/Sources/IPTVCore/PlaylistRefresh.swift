import Foundation

/// Automatic playlist refresh, as on the desktop: on start, then every three hours
/// while the app runs. Pure timing rules so they can be unit-tested without a clock.
public enum PlaylistRefresh {
	public static let intervalMs: Int64 = 3 * 3_600_000

	/// A refresh is due when none has finished yet, or the last one is at least [intervalMs] old.
	public static func isDue(lastMs: Int64, nowMs: Int64) -> Bool { lastMs <= 0 || nowMs - lastMs >= intervalMs }

	/// Milliseconds until the next automatic refresh; 0 when one is already due.
	public static func delayMs(lastMs: Int64, nowMs: Int64) -> Int64 { isDue(lastMs: lastMs, nowMs: nowMs) ? 0 : lastMs + intervalMs - nowMs }
}
