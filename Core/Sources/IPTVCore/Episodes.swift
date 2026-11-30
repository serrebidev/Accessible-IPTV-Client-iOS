import Foundation

/// Desktop Previous / Next Episode and Automatically Play the Next Episode.
public enum Episodes {
	public static let countdownSeconds = 10

	/// The episode [step] places from [key] in the show's season order; nil at either end, or
	/// when [key] is not in the list, so an unknown episode leaves playback unchanged.
	public static func neighbour(_ list: [Channel], of key: String, step: Int) -> Channel? {
		guard let i = list.firstIndex(where: { $0.key == key }) else { return nil }
		let j = i + step
		return list.indices.contains(j) ? list[j] : nil
	}
}
