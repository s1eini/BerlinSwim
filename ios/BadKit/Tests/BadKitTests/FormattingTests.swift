import Foundation
import Testing
@testable import BadKit

struct TemperatureFormattingTests {
    @Test(arguments: [
        ("de_DE", "26,5 °C", "26,5°"),
        ("en_US", "79.7°F", "79.7°"),
        ("en_GB", "26.5°C", "26.5°"),
        ("de_DE@mu=fahrenhe", "79,7 °F", "79,7°"),
    ])
    func followsLocaleUnit(locale: String, full: String, short: String) {
        let l = Locale(identifier: locale)
        #expect(Fmt.temperature(26.5, locale: l) == full)
        #expect(Fmt.shortTemperature(26.5, locale: l) == short)
    }
}
