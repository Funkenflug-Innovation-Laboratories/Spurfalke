# Prüfung von Spurfalke 1.0.0

## Routenberechnung

Verglichen wurden BRouter mit dem gebündelten Profil car-vario und denselben lokalen RD5-Dateien. Die erste Suche blieb unverändert. Im zweiten Durchlauf gewichtet BRouter für die Reihenfolge der offenen Wege die Luftlinie zum Ziel mit 1,0 statt 0. Die Ermittlung der Abbiegehinweise und die Prüfung bei Voitsberg laufen weiterhin.

Median aus je drei versetzt ausgeführten Berechnungen pro Einstellung nach einem Aufwärmlauf auf einem Windows-PC mit JDK 17. Start für alle drei Fälle ist 47.135, 15.389. Gemessen wurde nur die Hauptroute.

| Testziel | Entfernung | Vorher | Jetzt |
| --- | ---: | ---: | ---: |
| 46.998, 15.444 | 24,1 km | 637 ms | 247 ms |
| 45.806, 15.978 | 193,1 km | 2.664 ms | 1.987 ms |
| 47.812, 13.045 | 272,4 km | 3.832 ms | 2.437 ms |

Die Vergleichswerte für Koordinaten, Anweisungen, Zeitverlauf, Tempolimits und Tunnel stimmten pro Ziel überein. Das ist eine Stichprobe. Rechenzeiten auf dem Telefon, Kaltstarts, Routenalternativen und die Routenqualität auf anderen Strecken können abweichen.

## Android

Build 2 berücksichtigt die obere Position der Werkzeugleiste in der separaten Navigationsansicht. Im Cockpit liegen die einblendbaren Leisten unten. Der Test prüft die Position für beide Anordnungen.

135 lokale Tests mit den Offline-Testdaten bestanden, keine übersprungen. Die separaten Java-Tests für Fahrterkennung, Sensorverlauf, OBD und Belege bestanden. Android Lint meldete 0 Fehler und 86 Warnungen für den CAR-Debugbuild. Für alle drei APKs wurden Paketkennung, Label und Signatur geprüft. Motorcycle enthält keine Bluetooth-Berechtigung.

Der Umzug von CAR Test wurde auf einem Samsung Galaxy A71 überprüft. Die App hat die Kartendateien und die Entschlüsselung des übernommenen Zugangs geprüft. Auch nach einem weiteren Update zeigte der Zugang den gespeicherten Zustand. Beim Wechsel der Leisten änderte sich die Kartenhöhe im zweiten Test von 1.820 auf 1.451 Pixel. Der Mittelpunkt des Pfeils blieb im Kartenlayout mit und ohne Leisten und bei den beiden Zoomtasten auf derselben Position. Während dieser Messung fehlte der GPS-Fix. Eine echte FIN-Abfrage und die Zoomfunktion während der Fahrt stehen noch aus.

## iOS

Der erste SwiftUI-Prototyp hat auf einem Intel-Mac in GitHub Actions die drei Swift-Tests, den Simulator-Build und den Start im iPhone-Simulator bestanden. Das Projekt ist noch nicht auf einem physischen iPhone getestet.
