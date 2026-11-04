import Testing
@testable import JSTFTrails

struct UnitsTests {
    @Test("imperial shows miles, mph and feet")
    func imperial() {
        let u = UnitSystem.imperial
        #expect(u.distanceText(km: 1.609344) == "1.00 mi")
        #expect(u.speedText(mph: 10) == "10.0 mph")
        #expect(u.elevationText(meters: 100) == "328 ft")
    }

    @Test("metric shows kilometers, km/h and meters")
    func metric() {
        let u = UnitSystem.metric
        #expect(u.distanceText(km: 2.005) == "2.00 km" || u.distanceText(km: 2.005) == "2.01 km")
        #expect(u.speedText(mph: 10) == "16.1 km/h")
        #expect(u.elevationText(meters: 100) == "100 m")
    }

    @Test("values stored in miles or feet convert correctly")
    func fromImperialStorage() {
        #expect(UnitSystem.metric.distanceText(miles: 1, decimals: 2) == "1.61 km")
        #expect(UnitSystem.imperial.distanceText(miles: 1, decimals: 2) == "1.00 mi")
        #expect(UnitSystem.metric.elevationText(feet: 328.084) == "100 m")
        #expect(UnitSystem.imperial.elevationText(feet: 328) == "328 ft")
    }

    @Test("the unit can be left off where it is shown separately")
    func withoutUnit() {
        #expect(UnitSystem.imperial.distanceText(km: 1.609344, withUnit: false) == "1.00")
        #expect(UnitSystem.metric.speedText(mph: 10, withUnit: false) == "16.1")
    }

    @Test("zero stays zero")
    func zero() {
        #expect(UnitSystem.metric.distanceText(km: 0) == "0.00 km")
        #expect(UnitSystem.imperial.speedText(mph: 0) == "0.0 mph")
    }

    @Test("unit labels match the system")
    func labels() {
        #expect(UnitSystem.imperial.distanceUnit == "mi" && UnitSystem.metric.distanceUnit == "km")
        #expect(UnitSystem.imperial.speedUnit == "mph" && UnitSystem.metric.speedUnit == "km/h")
        #expect(UnitSystem.imperial.elevationUnit == "ft" && UnitSystem.metric.elevationUnit == "m")
    }
}

struct PaceTests {
    @Test("pace is time per mile or per kilometer")
    func pace() {
        // 1.609344 km (1 mi) in 12 minutes.
        #expect(UnitSystem.imperial.paceText(distanceKm: 1.609344, seconds: 720) == "12:00 /mi")
        #expect(UnitSystem.metric.paceText(distanceKm: 2, seconds: 600) == "5:00 /km")
    }

    @Test("seconds are zero-padded")
    func padding() {
        #expect(UnitSystem.metric.paceText(distanceKm: 1, seconds: 425) == "7:05 /km")
    }

    @Test("too little distance or time gives no pace")
    func tooLittle() {
        #expect(UnitSystem.metric.paceText(distanceKm: 0.01, seconds: 60) == nil)
        #expect(UnitSystem.metric.paceText(distanceKm: 1, seconds: 0) == nil)
    }
}
