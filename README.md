# Spurfalke 1.0.0

Spurfalke verbindet Offline-Navigation, Fahrtenbuch und Fahrzeugdaten. Die drei Android-Editionen haben eigene Paketkennungen. Der [iPhone-Prototyp](ios/README.md) hat ein separates SwiftUI-Projekt. Beide Plattformen lesen [denselben Fahrzeugkatalog](vehicles/catalog.json).

## Wechsel von der Android-Testversion

Ab 1.0.0 gelten neue Paketkennungen und eine neue Android-Release-Signatur. Die alte Testversion kann parallel installiert bleiben. Nur eine App für die Aufzeichnung verwenden.

1. Spurfalke CAR Test 0.9.30 und Spurfalke CAR 1.0.0 auf demselben Gerät installieren. Die neue App muss noch im Einrichtungsbildschirm sein. Android 9 oder neuer ist erforderlich.
2. In der Test-App unter **Einstellungen → Daten und Hilfe → Wechsel zu Spurfalke 1.0** die Übernahme freigeben. Die Aufzeichnung wird beendet. Die Freigabe erlischt nach zehn Minuten oder nach dem Import.
3. In der neuen App **Testdaten übernehmen** antippen. Die Apps überprüfen die Signaturen. Der Import prüft die Kopien der Offline-Dateien und übernimmt Fahrzeuge, Tankbuch, Fahrten, Einstellungen aus der Datenbank, Navigationsoptionen und unterstützte API-Zugänge. Die alte Kopie bleibt bestehen.
4. Zugänge für Paperless, Dawarich und die Markierungssynchronisierung werden auf dem Gerät neu verschlüsselt und auf Lesbarkeit geprüft. Die FIN wird beim nächsten Verbinden erneut gelesen. NAS-Zugänge und Systemberechtigungen separat einrichten.

## Fahrzeug und Verbindungen

- In **Einstellungen** nach FIN, Tank, GPS oder API suchen. Unter **Fahrzeugerkennung** liest CAR bei OBD-Verbindung die FIN über 09 02. Gültige Antworten werden verschlüsselt auf dem Gerät gespeichert. Bei einem geteilten Adapter die erste Zuordnung bestätigen. Eine neue FIN ersetzt keine bestehende. Während einer laufenden Fahrt bleibt das aktive Profil erhalten.
- Der Modellkatalog enthält vier VW-Varianten mit Quellen. Die FIN kann einen Golf-VII-Hinweis liefern. Erst nach Bestätigung wird das Modell übernommen. Eine eigene Tankgröße bleibt erhalten, bis eine Änderung ausdrücklich ausgewählt wird.
- Unter **Verbindungen** lassen sich gespeicherte API-Schlüssel über das Auge für maximal 20 Sekunden anzeigen. Die Anzeige blendet sich beim Fensterwechsel aus. Die Eingabefelder bleiben beim Anzeigen unverändert. Leere Eingaben erhalten den gespeicherten Schlüssel für dieselbe Adresse. App-Daten löschen oder deinstallieren entfernt die lokalen Schlüssel.
- Der Zoom bei aktiver GPS-Verfolgung hält die Mitte des Kartenausschnitts fest. Die Karte lässt sich weiterhin von Hand verschieben. Bei aktiver Suche wird der zweite BRouter-Durchlauf in Richtung des Ziels priorisiert. [Messwerte und Grenzen](docs/PRUEFUNG.md) beschreiben den Vergleich.

## Bauen

Android benötigt JDK 17, Gradle 8.9, Android SDK 35 und Build Tools 35.0.0. Für die Entwicklung erzeugt Gradle ein eigenes Paket mit der Endung .debug.

```sh
gradle -Pedition=CAR :app:hostTests :app:testDebugUnitTest :app:assembleDebug :app:lintDebug
gradle -Pedition=Motorcycle :app:assembleRelease
gradle -Pedition=LKW :app:assembleRelease
gradle -Pedition=CAR :app:assembleRelease
```

Signierte APKs setzen SPURFALKE_KEYSTORE für den Pfad zur PKCS12-Datei und SPURFALKE_STORE_PASSWORD für das Kennwort in der lokalen Prozessumgebung voraus. Der Alias lautet spurfalke. Ohne diese Angaben erzeugt der Release-Build eine unsignierte Datei. Für Updates die Paketkennung und das Zertifikat beibehalten und den versionCode erhöhen. Keine Schlüssel oder persönlichen Daten ins Repository legen.

## Bedienung und Navigation

- **Einstellungen → Cockpit und Bedienung → Bedienung nur im Stand** ist ab Werk aus. Mit dem Schalter begrenzt eine erkannte Bewegung die Bedienung. Frisches OBD-Tempo hat Vorrang vor GPS. Eine laufende Aufzeichnung allein sperrt die Menüs auch bei aktivierter Option nicht. Beim Fahrzeugwechsel wird die alte Fahrt geschlossen. Eingaben unterwegs einer mitfahrenden Person überlassen.
- Das Tempolimit steht in der Kartenansicht, im Cockpit und in den Live-Sensoren. Ohne aktive Route nutzt die App einen österreichischen Offline-Index der ausdrücklich eingetragenen Geschwindigkeiten. Ein Strich bedeutet, dass die Zuordnung fehlt oder unsicher ist. Das Schild zeigt eine Kartenangabe. Beschilderung, zeitabhängige Limits, Fahrzeugklasse und aktuelle Sperren vor Ort beachten.
- Die Hauptroute lässt sich starten, während die App die kürzere Alternative berechnet. Blau mit dunkelblauem Rand kennzeichnet die Hauptroute, Violett die Alternative. Die gefahrene Strecke verschwindet. Die GPS-Spur ohne Zielführung kann unter **Navigation und Sprachansagen** separat eingeschaltet werden.
- Nach zwei abweichenden GPS-Messungen versucht Spurfalke eine neue Route. Die Schwelle berücksichtigt die GPS-Genauigkeit. Für dasselbe Ziel ohne offene Stopps kann BRouter den Rest der Strecke wiederverwenden. Ziel, Meidepunkte und Profil müssen dazu passen. Der Fahrdienst betreut die aktive Route auch auf anderen Seiten.
- Für die B70 bei **Am Vorum in Voitsberg** prüft die App lokal, ob die kurze Rampe in die östliche Fahrtrichtung führt. In diesem Fall berechnet sie die Route mit gesperrtem Rampenzugang erneut. Der Test für den westlichen Anfahrtsweg verlangt die zweite Ausfahrt am Kreisverkehr und die Brücke. Die Korrektur betrifft diese Anschlussstelle. Weitere fehlerhafte oder fehlende Abbiegeverbote in den Kartendaten bleiben möglich.
- Bei GPS-Ausfall erscheint nach drei Sekunden eine als geschätzt gekennzeichnete Position entlang der Route. Frisches OBD-Tempo einschließlich 0 hat Vorrang. Andernfalls gilt das letzte Tempo, begrenzt durch ein bekanntes Kartenlimit. Außerhalb kartierter Tunnel endet die Schätzung spätestens nach 90 Sekunden mit OBD oder 45 Sekunden ohne OBD. Bei einem erkannten Tunnel reicht das Zeitfenster bis zum Ausgang, maximal 15 Minuten mit OBD oder 10 Minuten ohne OBD. Die Anzeige hält vor dem nächsten Manöver, Zwischenziel oder Ziel. Erst nach GPS-Rückkehr werden Abbiegungen bestätigt. Das Fahrtenbuch und die Synchronisierung erhalten nur echte GPS-Punkte.
- Unter **Einstellungen → Karte und Navigation → Navigation und Sprachansagen → Testansage abspielen** lässt sich die deutsche Offline-Stimme prüfen. Bei fehlender Stimme in den Android-Einstellungen ein deutsches Sprachpaket installieren. Abbiegungen und Ausfahrten bleiben bei ausgeblendeten Bedienelementen sichtbar. Bei schnellen Fahrten oder zugeordneten Ausfahrten gibt es eine Vorankündigung bis zu 1,5 km vorher.
- Mit aktiver Zielführung startet die Aufzeichnung beim nächsten gültigen GPS-Punkt und übersteht längeren Stillstand. Ankunft oder Abbruch geben die automatische Fahrterkennung wieder frei. Das manuelle Stoppen des GPS-Dienstes beendet die Aufzeichnung.

## Editionen für Android

| App | Build-Parameter | Paketkennung | Umfang |
| --- | --- | --- | --- |
| Spurfalke CAR | `-Pedition=CAR` | `at.mlautner.spurfalke.car` | GPS, Fahrzeugprofile und OBD |
| Spurfalke Motorcycle | `-Pedition=Motorcycle` | `at.mlautner.spurfalke.motorcycle` | GPS, Tankbuch, keine OBD-Menüs und keine Bluetooth-Berechtigung |
| Spurfalke LKW | `-Pedition=LKW` | `at.mlautner.spurfalke.lkw` | Testversion mit GPS und Standard-OBD |

Alle Varianten nutzen derzeit das Pkw-Straßenprofil. **LKW prüft keine Lkw-Verbote, Höhen, Breiten, Achslasten, Gewichtsgrenzen oder fahrzeugspezifischen Tempolimits.** Für Motorcycle gibt es ebenfalls noch kein eigenes Routingprofil. Jede Installation hat eigene Daten und Offline-Karten. Nur eine Variante gleichzeitig mit dem OBD-Adapter verbinden.

Die österreichischen Zusatzdaten stammen aus [OpenStreetMap](https://www.openstreetmap.org/copyright) über [Geofabrik](https://download.geofabrik.de/europe/austria.html) unter ODbL. Mit Installationen von Python und osmium erzeugt `python tools/limits.py austria.osm.pbf app/src/main/assets/austria.limits` den separaten Tempoindex. Stand des enthaltenen Index ist der 22. Dezember 2026. Nur benachbarte Kacheln werden im Hintergrund entpackt.

## Tanken und Live-Sensoren

- **Tanken** öffnet das Tankbuch direkt. Eine laufende Aufzeichnung, GPS-Drift oder fehlender Empfang verhindern den Eintrag nicht. Während der Fahrt die Eingabe einer mitfahrenden Person überlassen. Die Fahrterkennung läuft weiter.
- **Tank % einstellen** im Cockpit oder die Tankkachel unter **Fahrzeug → Live-Sensoren** öffnet den Füllstand. Ein aktueller OBD-Prozentwert hat Vorrang. Ein eigener Prozentwert ohne Verbrauch oder Tankgröße erscheint als „manuell“. Er ändert sich während der Fahrt nicht. Mit Tankgröße und Durchschnittsverbrauch oder einem passenden Tankbuchschnitt berechnet die App einen Schätzwert (≈). Bei fehlenden Daten bleibt der Wert offen.
- Eine Volltankung ohne Kilometerstand kann zwischen zwei Fahrten als Startwert dienen. Wenn der Eintrag erst später erfolgt, unter **Tanken → Tankstand → Tageszähler seit Volltanken** die bereits gefahrenen Kilometer eintragen. Dazu sind Tankgröße und Durchschnittsverbrauch für die Restberechnung nötig. Die App rechnet nur ab dem letzten Startwert. Nachträglich eingetragene Teilbetankungen vor diesem Startwert sind im Tageszähler nicht berücksichtigt. Das Fahrtenbuch und der kalibrierte Gesamtzähler bleiben unverändert.
- **Fahrzeug → Live-Sensoren** zeigt zuerst Tank, Motoröltemperatur, Verbrauch in l/h und l/min. Die drei Standardabfragen 01 2F, 01 5C und 01 5E laufen auch bei unvollständiger Sensorliste. Nach einer fehlenden Antwort versucht es die App nach 30 Sekunden erneut. Ein hängender optionaler Befehl wird beim Wiederverbinden übersprungen.
- Wenn der Motor keine l/h liefert, kann die App für erkanntes Benzin oder Diesel den Kraftstoffmassenstrom oder zeitlich passende Messwerte für Luftmasse und Breitband-Lambda nutzen. Solche Werte tragen ein ≈. Die App rechnet l/h durch 60 in l/min um. Ohne geeignete Quelle bleibt die Anzeige leer. Weder Kühlmitteltemperatur noch Motorlast ersetzen fehlende Sensoren.
- Der Katalog enthält 88 auswertbare Standardwerte. Die Liste richtet sich nach dem Fahrzeug. Die Rohdaten der gemeldeten Modus-01-Abfragen stehen darunter in Hexadezimalform. Die Funktion sendet keine Schreibbefehle und fragt keine herstellerspezifischen Steuergeräte ab.
- Die Kurven für die letzten 60 Sekunden laufen im Fahrdienst auch bei geschlossener Sensoransicht und im Stand. Unter **OBD und Sensoren → Sensoraufzeichnung und Warnungen** lassen sich die zusätzlichen Abfragen und die Speicherung zu GPS-Punkten getrennt steuern. Die dauerhafte Fahrtenbuchaufzeichnung bleibt an aufgezeichnete Fahrten mit gültigen GPS-Punkten gebunden. Die Messwertspalten enthalten empfangene Werte, keine geschätzten Verbräuche oder manuellen Prozentwerte.
- Beide Kartendarstellungen folgen der Spur aus dem Fahrdienst. Sie berücksichtigen beim Wiederöffnen die zuletzt aufgezeichneten Punkte der aktuellen Fahrt (bis zu 3.000). Bei GPS-Lücken über fünf Sekunden oder unplausiblen Sprüngen beginnt ein neuer Linienabschnitt.
