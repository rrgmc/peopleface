import Foundation
import Testing
@testable import PeopleFaceCore

struct NameOrderTests {
    @Test(arguments: ["en_US", "pt_BR"])
    func accentsAndCaseDoNotPushNamesToTheEnd(locale: String) {
        let names = ["Wilson", "Ângela", "andreia", "Érica", "Barbara", "Eduardo", "Íris", "Igor"]
        #expect(
            names.sortedByName(locale: Locale(identifier: locale)) { $0 }
                == ["andreia", "Ângela", "Barbara", "Eduardo", "Érica", "Igor", "Íris", "Wilson"])
    }

    @Test func accentsBreakTiesAndEqualNamesKeepTheirOrder() {
        let names = ["José", "jose", "Jose", "", "JOSE", "Josa"]
        #expect(
            names.sortedByName(locale: Locale(identifier: "pt_BR")) { $0 }
                == ["", "Josa", "jose", "Jose", "JOSE", "José"])
    }
}
