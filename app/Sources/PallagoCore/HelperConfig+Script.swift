import Foundation

extension HelperConfig {
  /// The same Python and environment, running another script from the helper directory.
  public func running(_ script: String) -> HelperConfig {
    var copy = self
    let directory = URL(fileURLWithPath: arguments[0]).deletingLastPathComponent()
    copy.arguments = [directory.appendingPathComponent(script).path]
    return copy
  }
}
