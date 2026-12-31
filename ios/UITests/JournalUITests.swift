import XCTest

final class JournalUITests: XCTestCase {
    private var app: XCUIApplication!
    private var car = false

    override func setUpWithError() throws {
        continueAfterFailure = false
        let device = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? ""
        let name = device.split(separator: " ")
        try XCTSkipUnless(name.count == 4 && name[0] == "Spurfalke" && name[1] == "UI" && Int(name[3]) != nil,
                          "Bitte bash ios/check-ui.sh mit frischem Simulator verwenden.")
        let edition = String(name[2])
        car = edition == "CAR"
        switch edition {
        case "CAR":
            app = XCUIApplication()
            app.launchArguments += ["-saveRoute", "YES"]
        case "Motorcycle": app = XCUIApplication(bundleIdentifier: "at.mlautner.spurfalke.ios.motorcycle")
        case "LKW": app = XCUIApplication(bundleIdentifier: "at.mlautner.spurfalke.ios.lkw")
        default: throw XCTSkip("Unbekannte Edition")
        }
        app.launch()
        XCTAssertTrue(app.staticTexts[edition].waitForExistence(timeout: 8), app.debugDescription)
        if car {
            XCTAssertTrue(app.tabBars.buttons["Tanken"].exists && app.tabBars.buttons["Einstellungen"].exists)
        } else {
            XCTAssertEqual(app.tabBars.buttons["Adapter"].exists, edition != "Motorcycle")
        }
    }

    private func expandSettings(_ title: String) {
        let group = app.buttons[title]
        if !group.exists || !group.isHittable { app.swipeUp() }
        XCTAssertTrue(group.waitForExistence(timeout: 4), app.debugDescription)
        if group.value as? String != "Geöffnet" { group.tap() }
    }

    private func tab(_ title: String) {
        if car {
            if title == "Karte" || title == "Fahren" {
                if app.tabBars.buttons["Fahren"].isSelected { return }
            }
            if title == "Buch" {
                app.tabBars.buttons["Tanken"].tap()
                app.buttons["Fahrten"].tap()
                return
            }
            if title == "Profil" {
                app.tabBars.buttons["Einstellungen"].tap()
                expandSettings("Fahrzeug und Tank")
                let profile = app.buttons["Profil und Kilometerstand"]
                if !profile.exists || !profile.isHittable { app.swipeUp() }
                XCTAssertTrue(profile.waitForExistence(timeout: 5), app.debugDescription)
                profile.tap()
                return
            }
        }
        let button = app.tabBars.buttons[title]
        XCTAssertTrue(button.waitForExistence(timeout: 10), app.debugDescription)
        button.tap()
    }

    private func snapshot(_ name: String) {
        let photo = XCTAttachment(screenshot: app.screenshot())
        photo.name = name
        photo.lifetime = .keepAlways
        add(photo)
    }

    private func checkTracking(_ value: String, timeout: TimeInterval = 6) {
        let button = app.buttons["recenter"]
        let matches = NSPredicate(format: "value == %@", value)
        let ready = XCTNSPredicateExpectation(predicate: matches, object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: timeout), .completed, app.debugDescription)
    }

    private func addFuel(_ km: String, _ amount: String) {
        let newFill = app.buttons["new-fill"]
        XCTAssertTrue(newFill.waitForExistence(timeout: 4))
        newFill.tap()
        let odometer = app.textFields["odometer"]
        XCTAssertTrue(odometer.waitForExistence(timeout: 4))
        odometer.tap()
        odometer.typeText(km)
        let litres = app.textFields["litres"]
        litres.tap()
        litres.typeText(amount)
        let save = app.buttons["Speichern"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
    }

    private func checkPaperlessInput() {
        let open = app.buttons["paper-open"]
        if !open.exists || !open.isHittable { app.swipeUp() }
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        let read = app.buttons["paper-start"]
        XCTAssertTrue(read.waitForExistence(timeout: 4))
        XCTAssertFalse(read.isEnabled)
        XCTAssertFalse(app.buttons["paper-check"].isEnabled)
        XCTAssertFalse(app.buttons["paper-sync"].exists)
        let archive = app.buttons["archive-start"]
        if !archive.exists || !archive.isHittable { app.swipeUp() }
        XCTAssertTrue(archive.waitForExistence(timeout: 4))
        XCTAssertFalse(archive.isEnabled)
        let address = app.textFields["paper-server"]
        if !address.isHittable { app.swipeDown() }
        address.tap()
        address.typeText("http://example.invalid")
        XCTAssertTrue(app.staticTexts["paper-invalid"].waitForExistence(timeout: 4))
        XCTAssertFalse(read.isEnabled)
        app.navigationBars.buttons.firstMatch.tap()
    }

    private func checkHeatingOnly() {
        app.buttons["new-fill"].tap()
        let kind = app.buttons["receipt-kind"].firstMatch
        XCTAssertTrue(kind.waitForExistence(timeout: 5), app.debugDescription)
        kind.tap()
        app.buttons["Heizöl"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Heizölbeleg"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.textFields["odometer"].exists)
        for (key, text) in [("litres", "2000"), ("receipt-unit", "1,20"), ("receipt-total", "2401")] {
            let field = app.textFields[key]
            if !field.isHittable { app.swipeUp() }
            field.tap()
            field.typeText(text)
        }
        let save = app.navigationBars.buttons["Speichern"]
        save.tap()
        let question = app.alerts["Abweichender Belegbetrag"]
        XCTAssertTrue(question.waitForExistence(timeout: 4))
        question.buttons["Korrigieren"].tap()
        save.tap()
        XCTAssertTrue(question.waitForExistence(timeout: 4))
        question.buttons["Speichern"].tap()
        let history = app.buttons["heating-open"]
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tab("Tanken")
        XCTAssertTrue(history.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Noch keine Tankung"].exists)
        XCTAssertFalse(app.buttons["export-csv"].exists)
        history.tap()
        let row = app.descendants(matching: .any)["heating-row"].firstMatch
        if !row.exists || !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 4), app.debugDescription)
        snapshot("Heizöl separat")
        app.navigationBars.buttons.firstMatch.tap()
    }

    private func checkExport(fuel: Bool) {
        let export = app.buttons["export-csv"]
        XCTAssertTrue(export.waitForExistence(timeout: 5))
        export.tap()
        let save = app.buttons["save-csv"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertTrue(save.isEnabled)
        let business = app.switches["export-business"].firstMatch
        let notes = app.switches["export-notes"].firstMatch
        if fuel {
            XCTAssertFalse(business.exists)
            XCTAssertFalse(notes.exists)
        } else {
            XCTAssertEqual(notes.value as? String, "0")
            business.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
            XCTAssertFalse(save.isEnabled)
        }
        app.buttons["cancel-csv"].tap()
    }

    private func openSensorSettings() {
        let link = app.buttons["Sensoraufzeichnung und Warnungen"]
        if !link.exists { expandSettings("OBD und Sensoren") }
        if !link.exists || !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 5), app.debugDescription)
        link.tap()
        XCTAssertTrue(app.textFields["sensor-temperature"].waitForExistence(timeout: 5), app.debugDescription)
    }

    private func checkSensorSettings() {
        openSensorSettings()
        let temperature = app.textFields["sensor-temperature"]
        let voltage = app.textFields["sensor-voltage"]
        let extra = app.switches["sensor-extras"].firstMatch
        let save = app.buttons["save-sensors"]
        XCTAssertEqual(extra.value as? String, "1")
        extra.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        temperature.tap()
        temperature.typeText("999")
        XCTAssertFalse(save.isEnabled)
        temperature.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "96")
        voltage.tap()
        voltage.typeText("11,4")
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.buttons["Sensoraufzeichnung und Warnungen"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tab("Einstellungen")
        openSensorSettings()
        XCTAssertEqual(temperature.value as? String, "96")
        XCTAssertEqual(voltage.value as? String, "11,4")
        XCTAssertEqual(extra.value as? String, "0")
        snapshot("Sensorwarnungen")
    }

    private func checkVehicleRecognition() {
        tab("Einstellungen")
        XCTAssertTrue(app.staticTexts["settings-status"].label.contains("FIN offen"))
        snapshot("Einstellungen")
        let search = app.textFields["settings-search"]
        search.tap()
        search.typeText("xyzabc")
        XCTAssertTrue(app.staticTexts["Keine passende Einstellung"].waitForExistence(timeout: 5))
        app.buttons["Suche löschen"].tap()
        search.tap()
        search.typeText("dawarich\n")
        let dawarich = app.buttons["dawarich-settings"].firstMatch
        XCTAssertTrue(dawarich.waitForExistence(timeout: 5))
        dawarich.tap()
        let connection = app.buttons["dawarich-check"]
        XCTAssertTrue(connection.waitForExistence(timeout: 5))
        XCTAssertFalse(connection.isEnabled)
        let server = app.textFields["dawarich-address"]
        server.tap()
        server.typeText("http://example.invalid")
        XCTAssertFalse(connection.isEnabled)
        XCTAssertFalse(app.buttons["dawarich-send"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Suche löschen"].waitForExistence(timeout: 5))
        app.buttons["Suche löschen"].tap()
        search.tap()
        search.typeText("fin\n")
        XCTAssertTrue(app.buttons["Modell und Tankvolumen"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Garage"].exists)
        snapshot("Einstellungen durchsuchen")
        app.buttons["Modell und Tankvolumen"].tap()
        let read = app.switches["vin-read"].firstMatch
        let auto = app.switches["vin-auto"].firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Noch keine FIN"].exists || app.staticTexts["vin-mask"].label == "Noch keine FIN")
        XCTAssertEqual(read.value as? String, "1")
        XCTAssertEqual(auto.value as? String, "1")
        auto.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        read.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertFalse(auto.isEnabled)
        app.terminate()
        app.launch()
        tab("Einstellungen")
        app.buttons["Fahrzeugerkennung"].tap()
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        XCTAssertEqual(read.value as? String, "0")
        XCTAssertEqual(auto.value as? String, "0")
        XCTAssertFalse(auto.isEnabled)
        XCTAssertFalse(app.buttons["vin-forget"].exists)
        read.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertTrue(auto.isEnabled)
        auto.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        snapshot("Fahrzeugerkennung")
        app.buttons["OBD-Adapter wählen"].tap()
        XCTAssertTrue(app.buttons["Adapter in der Nähe suchen"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
    }

    private func checkMountSettings() {
        tab("Einstellungen")
        let search = app.textFields["settings-search"]
        search.tap()
        search.typeText("Halterung\n")
        let link = app.buttons["mount-settings"]
        XCTAssertTrue(link.waitForExistence(timeout: 5), app.debugDescription)
        link.tap()
        XCTAssertTrue(app.navigationBars["Kompass & Gyroskop"].waitForExistence(timeout: 5))
        let unavailable = app.descendants(matching: .any)["mount-unavailable"].firstMatch
        let zero = app.buttons["mount-zero"]
        XCTAssertTrue(unavailable.waitForExistence(timeout: 3) || zero.exists, app.debugDescription)
        if unavailable.exists {
            XCTAssertFalse(zero.exists)
            XCTAssertFalse(app.buttons["mount-learn"].exists)
        }
        snapshot("Halterung")
        app.terminate()
        app.launch()
    }

    private func checkDriveSettings() {
        for enabled in ["1", "0"] {
            tab("Einstellungen")
            let search = app.textFields["settings-search"]
            search.tap()
            search.typeText("Vollbild\n")
            let link = app.buttons["drive-settings"]
            XCTAssertTrue(link.waitForExistence(timeout: 4), app.debugDescription)
            link.tap()
            let trail = app.switches["drive-trail"].firstMatch
            XCTAssertTrue(trail.waitForExistence(timeout: 4))
            XCTAssertEqual(trail.value as? String, enabled)
            let roads = app.switches["drive-roads"].firstMatch
            XCTAssertTrue(roads.waitForExistence(timeout: 4))
            XCTAssertEqual(roads.value as? String, "1")
            for key in ["full", "night", "compare", "coolant", "voltage"] {
                let option = app.switches["drive-" + key].firstMatch
                if !option.exists || !option.isHittable { app.swipeUp() }
                XCTAssertTrue(option.waitForExistence(timeout: 4))
                XCTAssertEqual(option.value as? String, "0")
            }
            if !trail.isHittable { app.swipeDown() }
            trail.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            XCTAssertEqual(trail.value as? String, enabled == "1" ? "0" : "1")
            if enabled == "0" { snapshot("Fahransicht") }
            app.terminate()
            app.launch()
        }
    }

    private func checkOBDConnection() {
        tab("Einstellungen")
        expandSettings("OBD und Sensoren")
        let link = app.buttons["Verbindung testen"]
        if !link.exists || !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 4), app.debugDescription)
        link.tap()
        XCTAssertTrue(app.staticTexts["Kein Adapter ausgewählt"].waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertEqual(app.staticTexts["obd-status"].label, "Nicht verbunden")
        XCTAssertTrue(app.staticTexts["GPS freigegeben"].exists)
        XCTAssertFalse(app.buttons["obd-test"].exists)
        XCTAssertFalse(app.buttons["Adapter vergessen"].exists)
        snapshot("OBD-Verbindung")
        app.buttons["Adapter wählen"].tap()
        XCTAssertTrue(app.buttons["Adapter in der Nähe suchen"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
    }

    func testTankbuch() {
        if car {
            checkVehicleRecognition()
            checkMountSettings()
            checkDriveSettings()
            checkOBDConnection()
            tab("Einstellungen")
            expandSettings("OBD und Sensoren")
            let faults = app.buttons["Fahrzeugstatus und Fehlercodes"]
            if !faults.exists || !faults.isHittable { app.swipeUp() }
            XCTAssertTrue(faults.waitForExistence(timeout: 5), app.debugDescription)
            faults.tap()
            let offline = app.staticTexts["Keine aktuellen OBD-Daten"]
            XCTAssertTrue(offline.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertFalse(app.staticTexts["Keine gespeicherten Codes gemeldet"].exists)
            snapshot("Fahrzeugstatus")
            app.buttons["Schließen"].tap()
            checkSensorSettings()
            app.terminate()
            app.launch()
            tab("Einstellungen")
            expandSettings("OBD und Sensoren")
            let sensors = app.buttons["Adapter und Live-Sensoren"]
            if !sensors.exists || !sensors.isHittable { app.swipeUp() }
            app.buttons["Adapter und Live-Sensoren"].tap()
            app.buttons["Fehlercodes"].tap()
            XCTAssertTrue(offline.waitForExistence(timeout: 5), app.debugDescription)
            app.buttons["Schließen"].tap()
            XCTAssertTrue(app.buttons["Adapter in der Nähe suchen"].exists)
            app.terminate()
            app.launch()
            tab("Einstellungen")
            expandSettings("Fahrzeug und Tank")
            app.buttons["Garage"].tap()
            app.buttons["OBD-Status und Fehlercodes"].tap()
            XCTAssertTrue(offline.waitForExistence(timeout: 5), app.debugDescription)
            app.buttons["Schließen"].tap()
            app.buttons["Termin oder Kilometerstand"].tap()
            let save = app.buttons["Speichern"]
            XCTAssertTrue(save.waitForExistence(timeout: 4))
            save.tap()
            XCTAssertTrue(app.buttons["Ausgabe eintragen"].waitForExistence(timeout: 5))
            app.buttons["Ausgabe eintragen"].tap()
            let value = app.textFields["garage-value"]
            XCTAssertTrue(value.waitForExistence(timeout: 4))
            XCTAssertFalse(save.isEnabled)
            value.tap()
            value.typeText("12,34")
            save.tap()
            XCTAssertTrue(app.buttons["Jahresübersicht"].waitForExistence(timeout: 5))
            app.terminate()
            app.launch()
            tab("Einstellungen")
            expandSettings("Fahrzeug und Tank")
            app.buttons["Garage"].tap()
            let oil = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Ölwechsel'")).firstMatch
            XCTAssertTrue(oil.waitForExistence(timeout: 5), app.debugDescription)
            snapshot("Garage")
            app.buttons["Jahresübersicht"].tap()
            let total = app.descendants(matching: .any)["annual-total"].firstMatch
            XCTAssertTrue(total.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue((total.label + (total.value as? String ?? "")).contains("12,34"), app.debugDescription)
            snapshot("Jahresbilanz")
            app.terminate()
            app.launch()
            tab("Einstellungen")
            expandSettings("Fahrzeug und Tank")
            app.buttons["Taxometer · Kilometerkosten"].tap()
            app.buttons["edit-costs"].tap()
            let price = app.textFields["cost-Kaufpreis in €"]
            XCTAssertTrue(price.waitForExistence(timeout: 5))
            price.tap()
            price.typeText("15000")
            app.buttons["Speichern"].tap()
            XCTAssertTrue(app.buttons["edit-costs"].waitForExistence(timeout: 5))
            snapshot("Taxometer")
            let coverage = app.buttons["Welche Strecken zählen?"]
            if !coverage.exists || !coverage.isHittable { app.swipeUp() }
            XCTAssertTrue(coverage.waitForExistence(timeout: 5), app.debugDescription)
            coverage.tap()
            XCTAssertTrue(app.staticTexts["coverage-trips"].waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertFalse(app.staticTexts["lambda-distance"].exists)
            app.terminate()
            app.launch()
        }
        tab("Buch")
        app.buttons["Tankbuch"].tap()
        addFuel("100", "40")
        addFuel("600", "30")
        app.terminate()
        app.launch()
        tab("Buch")
        app.buttons["Tankbuch"].tap()
        let result = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'l/100 km'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(result.label.contains("6,0") || result.label.contains("6.0"), result.label)
        checkExport(fuel: true)
        let profile = app.buttons["fuel-profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        profile.tap()
        let apply = app.buttons["apply-profile"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        XCTAssertFalse(apply.isEnabled)
        let km = app.switches["apply-km"].firstMatch
        let rate = app.switches["apply-rate"].firstMatch
        km.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertTrue(apply.isEnabled)
        app.buttons["cancel-profile"].tap()
        profile.tap()
        XCTAssertTrue(km.waitForExistence(timeout: 4))
        XCTAssertEqual(km.value as? String, "0")
        XCTAssertFalse(apply.isEnabled)
        rate.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        snapshot("Verbrauch ins Profil übernehmen")
        apply.tap()
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tab("Profil")
        let saved = app.textFields["profile-rate"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(saved.value as? String, "6,0")
        XCTAssertEqual(app.textFields["profile-km"].value as? String, "Offen")
        XCTAssertEqual(app.textFields["profile-distance"].value as? String, "Offen")
        if car {
            let sync = app.buttons["odometer-sync"]
            if !sync.exists || !sync.isHittable { app.swipeUp() }
            XCTAssertTrue(sync.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertFalse(sync.isEnabled)
            app.terminate()
            app.launch()
            tab("Einstellungen")
            expandSettings("Fahrzeug und Tank")
            app.buttons["Fahrzeuge wechseln"].tap()
            let name = app.textFields["Fahrzeugname"]
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            name.tap()
            name.typeText("Testwagen")
            app.buttons["Fahrzeug hinzufügen"].tap()
            XCTAssertTrue(app.staticTexts["Testwagen"].waitForExistence(timeout: 6), app.debugDescription)
            tab("Tanken")
            XCTAssertTrue(app.staticTexts["Noch keine Tankung"].waitForExistence(timeout: 5), app.debugDescription)
            checkPaperlessInput()
            checkHeatingOnly()
            tab("Einstellungen")
            openSensorSettings()
            XCTAssertEqual(app.textFields["sensor-temperature"].value as? String, "Aus")
            XCTAssertEqual(app.textFields["sensor-voltage"].value as? String, "Aus")
            XCTAssertEqual(app.switches["sensor-extras"].firstMatch.value as? String, "1")
            app.terminate()
            app.launch()
            tab("Einstellungen")
            expandSettings("Fahrzeug und Tank")
            app.buttons["Fahrzeuge wechseln"].tap()
            app.buttons["Mein Auto"].tap()
            XCTAssertTrue(app.staticTexts["Mein Auto"].waitForExistence(timeout: 6))
            tab("Tanken")
            XCTAssertTrue(result.waitForExistence(timeout: 5))
            XCTAssertTrue(result.label.contains("6,0") || result.label.contains("6.0"))
        }
    }

    func testLargeText() {
        app.terminate()
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
                               "-recordTrips", "NO"]
        app.launch()
        app.buttons["gps-toggle"].tap()
        tab("Karte")
        app.buttons["open-map"].tap()
        let centre = app.buttons["recenter"]
        XCTAssertTrue(centre.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(centre.isHittable && app.buttons["map-orientation"].isHittable)
        snapshot("Karte große Schrift")
        app.buttons["close-map"].tap()
        tab("Fahren")
        app.buttons["gps-toggle"].tap()
        tab("Buch")
        snapshot("Buch große Schrift")
        tab("Profil")
        XCTAssertTrue(app.textFields["profile-km"].waitForExistence(timeout: 5), app.debugDescription)
        snapshot("Profil große Schrift")
    }

    private func startTrip() {
        let record = app.switches["record-toggle"].firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 8), app.debugDescription)
        if record.value as? String != "1" {
            record.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        }
        let gps = app.buttons["gps-toggle"]
        gps.tap()
        let distance = app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' km' AND NOT label CONTAINS 'km/h'")).firstMatch
        XCTAssertTrue(distance.waitForExistence(timeout: 30), app.debugDescription)
    }

    func testInterruptedTrip() {
        if car {
            app.terminate()
            // Reuse a clean vehicle journal across the three launches in this test.
            // An earlier aborted drive in a different test must not count as a recovery here.
            app.launchArguments += ["-saveSensors", "YES", "-activeCar", UUID().uuidString]
            app.launch()
        }
        startTrip()
        app.terminate()
        app.launch()
        tab("Buch")
        let row = app.buttons["trip-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), app.debugDescription)
        row.tap()
        let flag = app.descendants(matching: .any)["recovered-trip"].firstMatch
        XCTAssertTrue(flag.waitForExistence(timeout: 5), app.debugDescription)
        if car {
            // The interruption warning can push the second map action below the fold.
            let map = app.buttons["In Apple Karten anzeigen"]
            if !map.waitForExistence(timeout: 2) || !map.isHittable { app.swipeUp() }
            XCTAssertTrue(map.waitForExistence(timeout: 6), app.debugDescription)
            XCTAssertTrue(app.buttons["replay-open"].waitForExistence(timeout: 4), app.debugDescription)
            let report = app.buttons["sensor-report"]
            let export = app.buttons["sensor-csv"]
            if !export.exists || !export.isHittable { app.swipeUp() }
            XCTAssertTrue(export.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertFalse(export.isEnabled)
            report.tap()
            XCTAssertTrue(app.staticTexts["sensor-coverage"].waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(app.staticTexts["sensor-empty"].exists)
            snapshot("OBD-Auswertung")
        }
        app.terminate()
        app.launch()
        tab("Buch")
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        let recovered = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Unterbrochen'"))
        XCTAssertEqual(recovered.count, 1)
    }

    func testGPS() {
        startTrip()
        if car {
            app.buttons["action-Parken"].tap()
            XCTAssertTrue(app.staticTexts["Parken · Position lokal gespeichert"].waitForExistence(timeout: 3))
            app.buttons["action-Gefahr"].tap()
            let nearby = app.descendants(matching: .any)["mark-nearby"].firstMatch
            XCTAssertTrue(nearby.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(nearby.label.contains("Gefahr-Markierung"), nearby.debugDescription)
            snapshot("CAR Offline-Cockpit")
        }
        tab("Karte")
        app.buttons["open-map"].tap()
        let recenter = app.buttons["recenter"]
        XCTAssertTrue(recenter.waitForExistence(timeout: 8), app.debugDescription)
        app.buttons["map-orientation"].tap()
        recenter.tap()
        // Keep a snapshot after the interpolated points have travelled past the marker.
        Thread.sleep(forTimeInterval: 5)
        snapshot("Karte mit simulierter Fahrt")
        app.buttons["close-map"].tap()
        XCTAssertTrue(app.buttons["open-map"].waitForExistence(timeout: 4))
        tab("Fahren")
        app.buttons["gps-toggle"].tap()
        app.terminate()
        app.launch()
        tab("Buch")
        let row = app.buttons["trip-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), app.debugDescription)
        checkExport(fuel: false)
        row.tap()
        XCTAssertTrue(app.staticTexts["Strecke"].waitForExistence(timeout: 4), app.debugDescription)
        if car { XCTAssertTrue(app.buttons["In Apple Karten anzeigen"].waitForExistence(timeout: 6)) }
        XCTAssertFalse(app.descendants(matching: .any)["recovered-trip"].firstMatch.exists)
        if car {
            checkSavedMarker()
            checkJoiningRecordedTrips()
        }
    }

    private func checkSavedMarker() {
        app.terminate()
        app.launch()
        tab("Einstellungen")
        let search = app.textFields["settings-search"]
        search.tap()
        search.typeText("Parkposition\n")
        let settings = app.buttons["mark-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 4))
        settings.tap()
        let hazard = app.buttons["marks-Gefahr"]
        XCTAssertTrue(hazard.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["marks-Parken"].exists)
        hazard.tap()
        let preview = app.buttons["Auf der Karte öffnen"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 4), app.debugDescription)
        preview.tap()
        XCTAssertTrue(app.buttons["Apple Karten · online"].waitForExistence(timeout: 4))
        snapshot("Gespeicherte Markierung")
        app.navigationBars.buttons.firstMatch.tap()
        let remove = app.buttons["Markierung löschen"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 4))
        remove.tap()
        let alert = app.alerts["Markierung löschen?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 4))
        alert.buttons["Abbrechen"].tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 4))
    }

    private func checkJoiningRecordedTrips() {
        app.terminate()
        app.launch()
        tab("Tanken")
        if app.staticTexts["Noch keine Tankung"].exists { addFuel("10", "10") }
        tab("Fahren")
        startTrip()
        app.buttons["gps-toggle"].tap()
        tab("Buch")
        let rows = app.buttons.matching(identifier: "trip-row")
        let earlier = rows.element(boundBy: 1)
        XCTAssertTrue(earlier.waitForExistence(timeout: 6), app.debugDescription)
        let previousCount = rows.count
        earlier.tap()
        let links = app.buttons["select-receipts"]
        XCTAssertTrue(links.waitForExistence(timeout: 5), app.debugDescription)
        links.tap()
        let receipt = app.switches["link-fill"].firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 6), app.debugDescription)
        receipt.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertEqual(receipt.value as? String, "1")
        app.navigationBars.buttons.firstMatch.tap()
        let join = app.buttons["join-trips"]
        XCTAssertTrue(join.waitForExistence(timeout: 5), app.debugDescription)
        join.tap()
        let question = app.alerts["Fahrten zusammenführen?"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.buttons["Abbrechen"].tap()
        join.tap()
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.buttons["Verbinden"].tap()
        XCTAssertTrue(app.buttons["export-csv"].waitForExistence(timeout: 8), app.debugDescription)
        app.terminate()
        app.launch()
        tab("Buch")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(rows.count, previousCount - 1)
        XCTAssertTrue(rows.firstMatch.label.contains("Tankbelege · 1"), rows.firstMatch.label)
        rows.firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["joined-pause"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["In Apple Karten anzeigen"].waitForExistence(timeout: 6))
        XCTAssertFalse(join.exists)
        snapshot("Verbundene Fahrt")
        links.tap()
        XCTAssertTrue(receipt.waitForExistence(timeout: 5))
        XCTAssertEqual(receipt.value as? String, "1")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Abbrechen"].tap()
        app.buttons["Kilometer und Ziele"].tap()
        let places = app.buttons["Häufige Ziele"]
        if !places.waitForExistence(timeout: 2) || !places.isHittable { app.swipeUp() }
        XCTAssertTrue(places.waitForExistence(timeout: 5), app.debugDescription)
        snapshot("Kilometer und Ziele")
        places.tap()
        XCTAssertTrue(app.staticTexts["Noch kein Ziel dreimal besucht."].waitForExistence(timeout: 8), app.debugDescription)
        checkPlaybackAndSplit()
    }

    private func checkPlaybackAndSplit() {
        app.terminate()
        app.launch()
        tab("Buch")
        let rows = app.buttons.matching(identifier: "trip-row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        let count = rows.count
        rows.firstMatch.tap()
        let open = app.buttons["replay-open"]
        if !open.waitForExistence(timeout: 3) || !open.isHittable { app.swipeUp() }
        open.tap()
        let start = app.buttons["replay-play"]
        let cut = app.buttons["replay-split"]
        let cursor = app.staticTexts["replay-index"]
        XCTAssertTrue(start.waitForExistence(timeout: 7), app.debugDescription)
        XCTAssertFalse(cut.isEnabled)
        let follow = app.buttons["replay-follow"]
        XCTAssertTrue(follow.waitForExistence(timeout: 5))
        follow.tap()
        XCTAssertTrue(follow.label.contains("Übersicht"))
        follow.tap()
        XCTAssertTrue(follow.label.contains("Position folgen"))
        let initial = cursor.label
        start.tap()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertNotEqual(initial, cursor.label)
        if start.label.contains("Pause") { start.tap() }
        let seek = app.sliders["replay-seek"]
        XCTAssertTrue(seek.waitForExistence(timeout: 4))
        seek.adjust(toNormalizedSliderPosition: 0.42)
        XCTAssertTrue(cut.isEnabled)
        let paused = cursor.label
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(paused, cursor.label)
        snapshot("Fahrtwiedergabe")
        cut.tap()
        let question = app.alerts["Fahrt an diesem Punkt teilen?"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.buttons["Abbrechen"].tap()
        XCTAssertEqual(paused, cursor.label)
        cut.tap()
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.buttons["Teilen"].tap()
        XCTAssertTrue(app.buttons["export-csv"].waitForExistence(timeout: 8), app.debugDescription)
        app.terminate()
        app.launch()
        tab("Buch")
        let earlier = rows.element(boundBy: 1)
        XCTAssertTrue(earlier.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(rows.count, count + 1)
        XCTAssertTrue(earlier.label.contains("Tankbelege · 1"))
        XCTAssertFalse(rows.firstMatch.label.contains("Tankbelege"))
        snapshot("Geteilte Fahrten")
    }

    private func checkLocalPlace(_ coordinate: XCUIElement) {
        func gone(_ element: XCUIElement) -> Bool {
            let absent = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
            return XCTWaiter.wait(for: [absent], timeout: 4) == .completed
        }
        XCTAssertTrue(coordinate.waitForExistence(timeout: 5), app.debugDescription)
        if !coordinate.isHittable { app.swipeUp() }
        coordinate.swipeLeft()
        let store = app.buttons["Ort speichern"].firstMatch
        XCTAssertTrue(store.waitForExistence(timeout: 4))
        store.tap()
        let name = app.textFields["nav-place-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        name.tap()
        name.typeText("Testwerkstatt")
        let save = app.buttons["nav-save-place"]
        if !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(gone(name))
        app.terminate()
        app.launch()
        app.buttons["action-Navi"].tap()
        let place = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Testwerkstatt")).firstMatch
        if !place.waitForExistence(timeout: 3) || !place.isHittable { app.swipeUp() }
        XCTAssertTrue(place.waitForExistence(timeout: 5), app.debugDescription)
        snapshot("Gespeicherter Ort")
        for action in ["Abbrechen", "Entfernen"] {
            place.swipeLeft()
            app.buttons["Entfernen"].firstMatch.tap()
            let question = app.alerts["Ort entfernen?"]
            XCTAssertTrue(question.waitForExistence(timeout: 4))
            question.buttons[action].tap()
            XCTAssertTrue(gone(question))
            if action == "Abbrechen" { XCTAssertTrue(place.exists) }
        }
        XCTAssertTrue(gone(place))
    }

    // SwiftUI creates rows lazily. The height of the GPX section and number of
    // saved places determine how many rows are visible on a particular iPhone.
    private func revealNavigationRow(_ element: XCUIElement, towardTop: Bool = false) {
        for _ in 0..<4 {
            if element.exists && element.isHittable { return }
            if towardTop { app.swipeDown() } else { app.swipeUp() }
        }
        XCTAssertTrue(element.waitForExistence(timeout: 4) && element.isHittable, app.debugDescription)
    }

    func testMapControls() {
        if car {
            tab("Einstellungen")
            expandSettings("Karte und Navigation")
            let assist = app.switches["tunnel-assist"].firstMatch
            if !assist.exists || !assist.isHittable { app.swipeUp() }
            XCTAssertTrue(assist.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertEqual(assist.value as? String, "1")
            assist.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
            XCTAssertEqual(assist.value as? String, "0")
            app.terminate()
            app.launch()
            app.buttons["action-Navi"].tap()
            let address = app.textFields["Graz Hauptplatz 1"]
            XCTAssertTrue(address.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["nav-map-pick"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["nav-save-current"].exists)
            let gpx = app.buttons["nav-import-gpx"].firstMatch
            revealNavigationRow(gpx)
            XCTAssertTrue(gpx.isEnabled)
            revealNavigationRow(assist)
            XCTAssertEqual(assist.value as? String, "0")
            assist.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
            XCTAssertEqual(assist.value as? String, "1")
            let laneData = app.staticTexts["nav-lane-data"].firstMatch
            revealNavigationRow(laneData)
            let indexReady = NSPredicate(format: "label CONTAINS %@", "Österreich · Spuren und Ausfahrten")
            let loaded = XCTNSPredicateExpectation(predicate: indexReady, object: laneData)
            XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 10), .completed, app.debugDescription)
            revealNavigationRow(address, towardTop: true)
            address.tap()
            address.typeText("Graz Hauptplatz 1")
            app.buttons["Ziel suchen"].tap()
            XCTAssertTrue(app.buttons["Hauptplatz 1 · 8010 Graz"].waitForExistence(timeout: 12), app.debugDescription)
            snapshot("Offline-Adressen")
            app.buttons["Schließen"].tap()
            app.buttons["action-Navi"].tap()
            XCTAssertTrue(address.waitForExistence(timeout: 5))
            address.tap()
            address.typeText("47.0717, 15.4312")
            app.buttons["Ziel suchen"].tap()
            checkLocalPlace(app.buttons["47.07170, 15.43120"])
            app.buttons["Schließen"].tap()
        }
        let record = app.switches["record-toggle"].firstMatch
        if record.value as? String == "1" {
            record.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        }
        app.buttons["gps-toggle"].tap()
        tab("Karte")
        app.buttons["open-map"].tap()
        let recenter = app.buttons["recenter"]
        XCTAssertTrue(recenter.waitForExistence(timeout: 10), app.debugDescription)
        if car { XCTAssertTrue(app.buttons["compass-center"].isHittable) }
        let map = app.maps.firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 5), app.debugDescription)
        checkTracking("Folgt der Position")
        map.swipeLeft()
        checkTracking("Pausiert")
        // A new position must not undo the gesture.
        Thread.sleep(forTimeInterval: 2)
        checkTracking("Pausiert")
        if car {
            checkTracking("Folgt der Position", timeout: 19)
        } else {
            recenter.tap()
            checkTracking("Folgt der Position")
        }
        map.pinch(withScale: 1.8, velocity: 2)
        checkTracking("Pausiert")
        recenter.tap()
        checkTracking("Folgt der Position")
        map.rotate(.pi / 3, withVelocity: 2)
        checkTracking("Pausiert")
        snapshot("Freier Kartenausschnitt")
        // check-ui.sh pauses and resumes the simulator's actual GPS stream.
        XCTContext.runActivity(named: "SF-GPS-PAUSE") { _ in
            checkTracking("GPS fehlt", timeout: 18)
            if car { XCTAssertFalse(app.staticTexts["map-estimate"].exists) }
            XCTAssertFalse(recenter.isEnabled)
            XCTAssertFalse(app.buttons["map-orientation"].isEnabled)
            if car { XCTAssertFalse(app.buttons["compass-center"].isEnabled) }
            XCTAssertFalse(app.staticTexts["map-speed"].exists)
            snapshot("GPS fehlt")
        }
        XCTContext.runActivity(named: "SF-GPS-RESUME") { _ in
            checkTracking("Pausiert", timeout: 18)
            XCTAssertTrue(recenter.isEnabled)
            if !car { XCTAssertTrue(app.staticTexts["map-speed"].exists) }
        }
        recenter.tap()
        checkTracking("Folgt der Position")
        app.buttons["close-map"].tap()
        app.buttons["open-map"].tap()
        checkTracking("Folgt der Position", timeout: 10)
        app.buttons["close-map"].tap()
        tab("Fahren")
        app.buttons["gps-toggle"].tap()
    }
}
