import Foundation

/// Tells games from other programs, because a notch of the wheel is one item in a game, and three lines of a text elsewhere.
public enum GameFinder {
    /// What is known about a program. `info` is its Info.plist.
    public static func isGame(program: URL?, info: [String: Any] = [:]) -> Bool {
        if let kind = info["LSApplicationCategoryType"] as? String, kind.contains("games") { return true }
        // Apple's own word for games, which turns on the Game Mode of macOS.
        if ["LSSupportsGameMode", "GCSupportsGameMode"].contains(where: { info[$0] as? Bool == true }) { return true }
        guard let path = program?.path.lowercased() else { return false }
        // A program with a window that is no app was nearly always started by a launcher, as games in Java or Wine are.
        if !path.contains(".app/") { return true }
        // The folders of Steam and of Ironveil. Their games often say nothing about themselves.
        return ["/steamapps/common/", "/ironveil/names/", "/ironveil/games/"].contains { path.contains($0) }
    }
}
