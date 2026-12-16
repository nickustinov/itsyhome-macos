//
//  MacDeviceIdentity.swift
//  macOSBridge
//
//  Non-blocking Mac name, hardware model, and hardware UUID (IOPlatformUUID)
//  used to name the HomeKit bridge / HA device and detect Migration Assistant
//  cloning so a copied bridge identity never impersonates the old Mac.
//

import Foundation
import IOKit
import SystemConfiguration

enum MacDeviceIdentity {

    /// Friendly Mac name (e.g. "Nick's MacBook Air") without blocking on DNS.
    static var computerName: String {
        if let name = SCDynamicStoreCopyComputerName(nil, nil) as String?,
           !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let host = ProcessInfo.processInfo.hostName
            .replacingOccurrences(of: ".local", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return host.isEmpty ? "Mac" : host
    }

    /// Stable hardware UUID from IOKit (IOPlatformUUID). Changes on a different Mac
    /// even after Migration Assistant copies Application Support and Keychain.
    static var hardwareUUID: String? {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("IOPlatformExpertDevice")
        )
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let prop = IORegistryEntryCreateCFProperty(
            service,
            kIOPlatformUUIDKey as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? String, !prop.isEmpty else {
            return nil
        }
        return prop
    }

    /// Hardware model identifier (e.g. "Mac15,12").
    static var modelIdentifier: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "Mac" }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        let model = String(cString: buffer)
        return model.isEmpty ? "Mac" : model
    }

    /// macOS version string (e.g. "27.2.0").
    static var osVersionString: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
}
