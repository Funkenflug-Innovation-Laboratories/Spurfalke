# Spurfalke CAR · Bluetooth-API v1

Ein Android-Handy liest den OBD-Adapter. Sechs Plätze stehen für gekoppelte Geräte über Bluetooth Classic bereit. Die tatsächliche Zahl gleichzeitiger Verbindungen hängt von den Geräten ab. Pro Gerät wird ein Platz verwendet.

## Zwei Android-Geräte verbinden

1. Kopple das vordere Handy mit dem OBD-Adapter und mit den hinteren Geräten in den Android-Bluetooth-Einstellungen. Nur das vordere Handy benötigt den Adapter.
2. Starte vorn den Fahrdienst mit ausgewähltem Adapter. Öffne **Einstellungen → OBD und Sensoren → OBD teilen und Zweitdisplay**. Tippe auf **Platz 1 freigeben**, wähle das hintere Gerät und bestätige. Prüfe bei ähnlichen Gerätenamen die letzten beiden Adressblöcke.
3. Öffne hinten auf dem Willkommensbildschirm **Als Zweitdisplay öffnen** oder den gleichen Menüpunkt in den Einstellungen. Falls dort bereits ein OBD-Adapter ausgewählt ist, deaktiviere ihn zuerst in Spurfalke. Erlaube den Zugriff auf Geräte in der Nähe. Wähle **Sender auswählen**, das vordere Handy und **Platz 1**. Die reine Anzeige benötigt weder ein eigenes Fahrzeugprofil noch eine Standortfreigabe.
4. Nutze für weitere Geräte jeweils einen freien Platz. Während der Empfang aktiv ist, bleibt der Bildschirm an. Nach dem Wechsel in den Hintergrund trennt die Anzeige die Verbindung. Beim Zurückkehren versucht sie es erneut.
5. Optional lässt sich am Sender **Karte teilen** für den gewünschten Platz einschalten. Das Bild kann den Standort, die Route und Markierungen zeigen. Diese Freigabe ist anfangs aus. **Karte ausschalten** beendet sie unabhängig von den Fahrzeugwerten. Nur bei sichtbarer Cockpit- oder Vollbildkarte, aktuellem GPS und Live-Daten wird ein neues Bild erzeugt. Auf dem Zweitdisplay sind dafür keine eigenen Karten nötig.

**Freigabe beenden** öffnet man am Sender über **Platz sperren** oder **Alle Freigaben beenden**. Ein Fahrzeug- oder Adapterwechsel, das Ende des Fahrdienstes und der Neustart der Sender-App beenden die Freigabe ebenfalls. Sie wird nicht gesichert. Eine Freigabe gilt für das ausgewählte Gerät einschließlich seiner zugriffsberechtigten Apps. Sie ist keine Beschränkung auf eine bestimmte App.

## Anbindung anderer Apps

Verwende einen authentifizierten [RFCOMM-Socket unter Android](https://developer.android.com/develop/connectivity/bluetooth/connect-bluetooth-devices) zum gekoppelten **Sender**. Pro Platz und Gerät ist eine Verbindung vorgesehen. Ab Android 12 ist für die Verbindung eine [Bluetooth-Berechtigung](https://developer.android.com/develop/connectivity/bluetooth/bt-permissions) erforderlich.

| Platz | Dienst-UUID |
|---|---|
| 1 | `72d28075-a563-437c-9a03-12fe03c7bb31` |
| 2 | `72d28075-a563-437c-9a03-12fe03c7bb32` |
| 3 | `72d28075-a563-437c-9a03-12fe03c7bb33` |
| 4 | `72d28075-a563-437c-9a03-12fe03c7bb34` |
| 5 | `72d28075-a563-437c-9a03-12fe03c7bb35` |
| 6 | `72d28075-a563-437c-9a03-12fe03c7bb36` |

Der Sender liefert ungefähr einmal pro Sekunde ein JSON-Objekt in UTF-8, abgeschlossen mit LF. Der Empfänger sendet keine Befehle. Es gibt keinen HTTP-Port. Die Datenfelder enthalten keine GPS-Koordinaten, Kennzeichen, FIN, Bluetooth-Adressen, Fahrten oder OBD-Rohdaten. Das optionale Bild enthält den sichtbaren Kartenausschnitt. Der Empfang füllt ausschließlich die Zweitanzeige.

Beispiel mit künstlichen Werten

```json
{"v":1,"online":true,"kmh":50,"rpm":1500,"coolantC":88,"lph":2.5,"l100":5,"estimated":true,"airLph":2.5}
{"v":1,"online":false}
```

Jede Zeile ersetzt die vorherigen Messwerte vollständig. Fehlende Felder bedeuten „kein aktueller Wert“. Eine echte Null bleibt sichtbar. Bei `online=false`, Verbindungsabbruch oder mehr als 3,5 Sekunden ohne Paket die Anzeige leeren. Nur Version 1 akzeptieren. Die maximale Zeilenlänge ohne LF beträgt 4096 Byte, bei einem Paket mit `mapJpeg` 49152 Byte. Bei älteren Empfängern mit fester 4096-Byte-Grenze die Karte ausgeschaltet lassen.

| Feld | Bedeutung |
|---|---|
| `v`, `online` | Versionsnummer 1 und Verfügbarkeit aktueller OBD-Daten |
| `kmh`, `rpm` | Fahrzeuggeschwindigkeit in km/h und Motordrehzahl in U/min |
| `coolantC`, `oilC` | Kühlmittel- und Öltemperatur in °C |
| `volts`, `boostBar` | Steuergerätespannung in V und relativer Ladedruck in bar |
| `loadPct`, `airGps` | Motorlast in Prozent und Luftmasse in g/s |
| `tankPct` | Fahrzeugwert in Prozent, ggf. aus gemeldeten Litern und eingestelltem Tankvolumen. Kein manueller oder hochgerechneter Resttank |
| `rangeKm` | Aktuelle Restreichweite aus dem Kombiinstrument in km |
| `tankEstimatePct`, `rangeEstimateKm` | Nur bei fehlendem jeweiligem Fahrzeugwert. Schätzungen aus Tankdaten und Durchschnittsverbrauch mit ≈ markieren |
| `tankTestPct` | Experimenteller Vergleichswert des Golf VII Diesel. Nur bei frischem 22B0 und plausibler Menge unter der unbestätigten Annahme Milliliter. Separat als „VW-Test“ anzeigen. Die feste Referenz bleibt auf dem Sender. Für Reichweite und Warnungen ungeeignet |
| `mapLive`, `mapJpeg` | Separat freigegebenes Bild. Nur bei `mapLive=true` bis zum nächsten Bild oder höchstens sechs Sekunden behalten. Fehlt das Flag, Bild sofort entfernen |
| `dpf` | Laufende DPF-Regeneration als Wahrheitswert, nur bei bestätigtem Status |
| `lph`, `estimated` | Ausgewählter Kraftstoffdurchfluss in l/h und Kennzeichnung einer Berechnung |
| `l100` | Momentanverbrauch in l/100 km ab 5 km/h |
| `directLph`, `massLph`, `airLph`, `injectionLph` | Verfügbare Einzelwerte in l/h aus direktem Durchfluss, Kraftstoffmasse, Luftmasse plus Lambda oder Einspritzmenge plus Drehzahl |

## Ein ESP32 pro Bildschirm

Für diese Schnittstelle eignet sich der [ursprüngliche ESP32 mit Bluetooth Classic](https://docs.espressif.com/projects/esp-idf/en/stable/esp32/api-reference/bluetooth/classic_bt.html). Prüfe vor dem Kauf die [Unterstützung für BR/EDR](https://docs.espressif.com/projects/esp-idf/en/stable/esp32s3/api-guides/bt-architecture/overview.html). Der ESP32-S3 und der C3 unterstützen hier nur Bluetooth LE.

Die Firmware muss den Sender koppeln, per SDP die Dienst-UUID des Platzes auflösen und als Client den verschlüsselten RFCOMM-Kanal öffnen. Eine feste Standard-SPP-UUID genügt dafür nicht. Für die Karte empfiehlt sich PSRAM. Der Sender zeichnet das Bild etwa alle drei Sekunden. `mapJpeg` ist Base64 ohne Zeilenumbruch, maximal 40960 Zeichen, mit einem JPEG von 320 × 240 Pixeln und höchstens 30720 Byte. Vor dem Dekodieren Typ und Maße prüfen. Beim Anzeigen den Hinweis „© OpenStreetMap-Mitwirkende · ODbL“ ergänzen. Ein ESP32 mit Display benötigt passende Firmware für diese Schnittstelle und den jeweiligen Displaycontroller.
