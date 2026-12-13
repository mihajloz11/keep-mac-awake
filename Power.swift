import Foundation
import IOKit.pwr_mgt

let appName = "Keep Mac Awake"

enum AwakeError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let message): return message
        }
    }
}

struct IdleAssertion {
    private var identifier: IOPMAssertionID = 0
    var isActive: Bool { identifier != 0 }

    mutating func setActive(_ active: Bool) throws {
        guard active != isActive else { return }
        if active {
            var newIdentifier: IOPMAssertionID = 0
            let result = IOPMAssertionCreateWithName(
                "PreventUserIdleSystemSleep" as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                appName as CFString,
                &newIdentifier
            )
            guard result == kIOReturnSuccess, newIdentifier != 0 else {
                throw AwakeError.message("macOS could not start the keep-awake session.")
            }
            identifier = newIdentifier
        } else {
            guard IOPMAssertionRelease(identifier) == kIOReturnSuccess else {
                throw AwakeError.message("macOS could not end the keep-awake session.")
            }
            identifier = 0
        }
    }
}

func systemShowsAwakeSession() throws -> Bool {
    var assertions: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsByProcess(&assertions) == kIOReturnSuccess,
          let byProcess = assertions?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else {
        throw AwakeError.message("Could not read the Mac’s power assertions.")
    }
    return byProcess.values.joined().contains { assertion in
        assertion["AssertName"] as? String == appName &&
        assertion["AssertType"] as? String == "PreventUserIdleSystemSleep" &&
        assertion["AssertLevel"] as? Int == Int(kIOPMAssertionLevelOn)
    }
}
