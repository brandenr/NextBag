import NextBagKit
import SwiftUI

extension EnvironmentValues {
  /// The outside services views use. The app puts the live ones in from
  /// `ServiceSettings`; previews and tests can pass fakes.
  @Entry var services: AppServices = .unconfigured
}
