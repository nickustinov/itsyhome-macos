//
//  TemperatureFormatterTests.swift
//  macOSBridgeTests
//
//  Tests for temperature display and unit-aware stepping
//

import XCTest
@testable import macOSBridge

final class TemperatureFormatterTests: XCTestCase {

    private var savedUnit: String!

    override func setUp() {
        super.setUp()
        savedUnit = PreferencesManager.shared.temperatureUnit
    }

    override func tearDown() {
        PreferencesManager.shared.temperatureUnit = savedUnit
        super.tearDown()
    }

    // MARK: - Stepping in Fahrenheit (issue #137: 72 skipped to 70)

    func testFahrenheitStepDownHitsEveryDegree() {
        PreferencesManager.shared.temperatureUnit = "fahrenheit"

        // Nest at 72°F reports 22.0°C; stepping down must display 71, not 70
        var celsius = 22.0
        XCTAssertEqual(TemperatureFormatter.format(celsius), "72°")

        celsius = TemperatureFormatter.step(celsius, by: -1)
        XCTAssertEqual(TemperatureFormatter.format(celsius), "71°")

        celsius = TemperatureFormatter.step(celsius, by: -1)
        XCTAssertEqual(TemperatureFormatter.format(celsius), "70°")
    }

    func testFahrenheitStepUpHitsEveryDegree() {
        PreferencesManager.shared.temperatureUnit = "fahrenheit"

        var celsius = 21.0 // displays 70°F
        XCTAssertEqual(TemperatureFormatter.format(celsius), "70°")

        celsius = TemperatureFormatter.step(celsius, by: 1)
        XCTAssertEqual(TemperatureFormatter.format(celsius), "71°")

        celsius = TemperatureFormatter.step(celsius, by: 1)
        XCTAssertEqual(TemperatureFormatter.format(celsius), "72°")
    }

    func testFahrenheitStepFromHalfDegreeCelsius() {
        PreferencesManager.shared.temperatureUnit = "fahrenheit"

        // Devices snapping to 0.5°C grids must still step one displayed degree
        let celsius = 21.5 // 70.7°F, displays 71°
        XCTAssertEqual(TemperatureFormatter.format(celsius), "71°")

        let down = TemperatureFormatter.step(celsius, by: -1)
        XCTAssertEqual(TemperatureFormatter.format(down), "70°")

        let up = TemperatureFormatter.step(celsius, by: 1)
        XCTAssertEqual(TemperatureFormatter.format(up), "72°")
    }

    // MARK: - Stepping in Celsius (unchanged behaviour)

    func testCelsiusStepIsOneDegree() {
        PreferencesManager.shared.temperatureUnit = "celsius"

        XCTAssertEqual(TemperatureFormatter.step(22.0, by: -1), 21.0)
        XCTAssertEqual(TemperatureFormatter.step(22.0, by: 1), 23.0)
    }

    // MARK: - Conversion round trip

    func testConversionRoundTrip() {
        let celsius = 21.11
        let roundTripped = TemperatureFormatter.fahrenheitToCelsius(TemperatureFormatter.celsiusToFahrenheit(celsius))
        XCTAssertEqual(roundTripped, celsius, accuracy: 0.0001)
    }

    // MARK: - UI step derivation from characteristic metadata

    func testUIStepDefaultsToWholeDegreeWithoutMetadata() {
        XCTAssertEqual(TemperatureFormatter.uiStep(nil), 1.0)
        XCTAssertEqual(TemperatureFormatter.uiStep(0), 1.0)
        XCTAssertEqual(TemperatureFormatter.uiStep(-1), 1.0)
    }

    func testUIStepRoundsUpToNearestHalfDegree() {
        // HomeKit's spec default step is 0.1°C; clicking in 0.1° increments
        // is unusable, so anything below 0.5 floors to 0.5
        XCTAssertEqual(TemperatureFormatter.uiStep(0.1), 0.5)
        XCTAssertEqual(TemperatureFormatter.uiStep(0.5), 0.5)
        XCTAssertEqual(TemperatureFormatter.uiStep(0.6), 1.0)
        XCTAssertEqual(TemperatureFormatter.uiStep(1.0), 1.0)
        XCTAssertEqual(TemperatureFormatter.uiStep(2.0), 2.0)
    }

    // MARK: - Stepping in Celsius on a half-degree grid

    func testCelsiusHalfDegreeStepFromOnGridValue() {
        PreferencesManager.shared.temperatureUnit = "celsius"

        XCTAssertEqual(TemperatureFormatter.step(21.0, by: 1, step: 0.5), 21.5)
        XCTAssertEqual(TemperatureFormatter.step(21.0, by: -1, step: 0.5), 20.5)
    }

    func testCelsiusHalfDegreeStepSnapsOffGridValueToGrid() {
        PreferencesManager.shared.temperatureUnit = "celsius"

        // An off-grid 21.3°C lands on the next grid line, not 21.8/20.8
        XCTAssertEqual(TemperatureFormatter.step(21.3, by: 1, step: 0.5), 21.5)
        XCTAssertEqual(TemperatureFormatter.step(21.3, by: -1, step: 0.5), 21.0)
    }

    func testCelsiusHalfDegreeStepAbsorbsFloatNoise() {
        PreferencesManager.shared.temperatureUnit = "celsius"

        // Float noise just under 21.0°C must step as if it were on grid
        XCTAssertEqual(TemperatureFormatter.step(20.9999999999, by: 1, step: 0.5), 21.5)
    }

    func testCelsiusDefaultStepStaysOneDegree() {
        PreferencesManager.shared.temperatureUnit = "celsius"

        // Explicit step 1.0 matches testCelsiusStepIsOneDegree's semantics
        XCTAssertEqual(TemperatureFormatter.step(22.0, by: -1, step: 1.0), 21.0)
        XCTAssertEqual(TemperatureFormatter.step(22.0, by: 1, step: 1.0), 23.0)
    }

    // MARK: - Stepping in Fahrenheit ignores the Celsius step grid

    func testFahrenheitStepWithHalfDegreeGridStillMovesOneDisplayedDegree() {
        PreferencesManager.shared.temperatureUnit = "fahrenheit"

        // Mirrors testFahrenheitStepDownHitsEveryDegree with a 0.5°C device
        // grid present; Fahrenheit stepping stays one displayed degree
        var celsius = 22.0
        XCTAssertEqual(TemperatureFormatter.format(celsius), "72°")

        celsius = TemperatureFormatter.step(celsius, by: -1, step: 0.5)
        XCTAssertEqual(TemperatureFormatter.format(celsius), "71°")

        celsius = TemperatureFormatter.step(celsius, by: -1, step: 0.5)
        XCTAssertEqual(TemperatureFormatter.format(celsius), "70°")
    }

    // MARK: - Setpoint display keeps half degrees visible in Celsius

    func testFormatSetpointCelsiusWholeAndHalfDegrees() {
        PreferencesManager.shared.temperatureUnit = "celsius"

        XCTAssertEqual(TemperatureFormatter.formatSetpoint(21.0), "21°")
        XCTAssertEqual(TemperatureFormatter.formatSetpoint(21.5), "21.5°")
        // Values within 0.05 of a whole number render without decimals
        XCTAssertEqual(TemperatureFormatter.formatSetpoint(20.999999999), "21°")
    }

    func testFormatSetpointCelsiusNegativeHalfDegree() {
        PreferencesManager.shared.temperatureUnit = "celsius"

        XCTAssertEqual(TemperatureFormatter.formatSetpoint(-0.5), "-0.5°")
    }

    // MARK: - Fahrenheit setpoints round to the nearest degree, as Apple's Home app does

    func testFormatSetpointFahrenheitRoundsToNearestDegree() {
        PreferencesManager.shared.temperatureUnit = "fahrenheit"

        XCTAssertEqual(TemperatureFormatter.formatSetpoint(21.5), "71°") // 70.7°F
        XCTAssertEqual(TemperatureFormatter.formatSetpoint(19.5), "67°") // 67.1°F
        XCTAssertEqual(TemperatureFormatter.formatSetpoint(20.0), "68°")
    }

    func testFahrenheitSetpointStepsBelow68AfterFloatEcho() {
        PreferencesManager.shared.temperatureUnit = "fahrenheit"

        // Setpoints are written as Float and HomeKit reports that Float back:
        // 67°F is 19.4444°C, which echoes as 67.0000004°F. Ceil showed it as
        // 68° and the next step started from 68 again, so a Nest stuck at 68°
        var celsius = 20.0
        XCTAssertEqual(TemperatureFormatter.formatSetpoint(celsius), "68°")

        for expected in ["67°", "66°", "65°", "64°"] {
            celsius = Double(Float(TemperatureFormatter.step(celsius, by: -1, step: 0.5)))
            XCTAssertEqual(TemperatureFormatter.formatSetpoint(celsius), expected)
        }
    }

    func testFahrenheitSetpointStepsUpPast72AfterFloatEcho() {
        PreferencesManager.shared.temperatureUnit = "fahrenheit"

        // 73°F echoes as 73.0000015°F; ceil showed 74° and skipped 73
        var celsius = 22.0 // 71.6°F
        XCTAssertEqual(TemperatureFormatter.formatSetpoint(celsius), "72°")

        for expected in ["73°", "74°", "75°"] {
            celsius = Double(Float(TemperatureFormatter.step(celsius, by: 1, step: 0.5)))
            XCTAssertEqual(TemperatureFormatter.formatSetpoint(celsius), expected)
        }
    }

    func testFahrenheitSetpointStepsOnHalfDegreeDeviceGrid() {
        PreferencesManager.shared.temperatureUnit = "fahrenheit"

        // A device that snaps writes to 0.5°C stores 66°F (18.89°C) as 19.0°C
        // (66.2°F); the next step down must still leave 66°
        let snapped = 19.0
        XCTAssertEqual(TemperatureFormatter.formatSetpoint(snapped), "66°")
        let down = TemperatureFormatter.step(snapped, by: -1, step: 0.5)
        XCTAssertEqual(TemperatureFormatter.formatSetpoint((down * 2).rounded() / 2), "65°")
    }
}
