# Prüfung von Spurfalke

## Android CAR 1.0.1 · Build 4

Auf dem Galaxy A71 wurde das signierte Update von 1.0.0 Build 2 über Build 3 auf Build 4 installiert. Das vorhandene Profil und die Tankdaten blieben erhalten. Im Stand öffnete das Vollbild in Build 3 bei bereits verfügbarem GPS-Punkt zunächst die Mitte des Kartenpakets. Build 4 öffnete die richtige Umgebung mit passender Zoomstufe ohne zusätzlichen Tastendruck.

Beim Ausblenden der Leisten wuchs der sichtbare Kartenausschnitt im Cockpit von 1.377 auf 1.746 Pixel Höhe. Die Kartenfläche blieb 1.032 × 2.392 Pixel groß, die Pfeilmitte lag weiterhin bei (516, 826) im Kartenlayout. Im Vollbild blieb die Kartenfläche 1.080 × 3.163 Pixel groß. Die Änderung der oberen Leiste um 142 Pixel wurde durch die Lage des Pfeils ausgeglichen. In Cockpit, Vollbild und Navi ließ sich die 0°-Taste nach dem Verschieben der Karte verwenden.

146 lokale Tests mit den Offline-Testdaten bestanden ohne Auslassungen. Abgedeckt sind unter anderem der erste GPS-Punkt vor dem Einblenden der Karte, Doppeltipp, Berührung während der Nachführung, GPS-Ausreißer, Kurvenfahrten sowie nachgebildete OBD- und VW-Antworten. Die separaten Java-Tests für Fahrterkennung, Sensorverlauf, OBD und Belege bestanden ebenfalls.

Der Bluetooth-Adapter war beim Gerätetest nicht erreichbar. Für die Prüfung am Fahrzeug bleiben der Vergleich der Tank- und Ölwerte mit dem Kombiinstrument und die automatische Ausrichtung bei gerader Fahrt offen. Die VW-Option ist bei der Installation standardmäßig ausgeschaltet.

## Spurfalke 1.0.0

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
