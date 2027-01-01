# Spurfalke CAR · Bluetooth-API v1

Ein Android-Handy kann die sichtbare GPS-Karte und optional Fahrzeugwerte vom OBD-Adapter übertragen. Sechs Plätze stehen für gekoppelte Geräte über Bluetooth Classic bereit. Die tatsächliche Zahl gleichzeitiger Verbindungen hängt von den Geräten ab. Pro Gerät wird ein Platz verwendet.

## Zwei Android-Geräte verbinden

1. Kopple die Handys in den Android-Bluetooth-Einstellungen. Für Fahrzeugwerte kopple zusätzlich das vordere Handy mit dem OBD-Adapter. Für die Karte ohne OBD brauchen beide Handys mindestens CAR 1.0.10.
2. Starte vorn den Fahrdienst und öffne **Einstellungen → OBD und Sensoren → OBD teilen und Zweitdisplay**. Mit eingerichtetem Adapter wähle **Platz 1 freigeben**. Das geht auch bei ausgeschalteter Zündung. Ohne eingerichteten Adapter wähle **Eigene Karte ohne OBD senden → Karte auf Platz 1 freigeben**. Wähle das hintere Gerät und bestätige. Prüfe bei ähnlichen Gerätenamen die letzten beiden Adressblöcke.
3. Öffne hinten auf dem Willkommensbildschirm **Als Zweitdisplay öffnen** oder den gleichen Menüpunkt in den Einstellungen. Falls dort bereits ein OBD-Adapter ausgewählt ist, deaktiviere ihn zuerst in Spurfalke. Erlaube den Zugriff auf Geräte in der Nähe. Wähle **Sender auswählen**, das vordere Handy und **Platz 1**. Die reine Anzeige benötigt weder ein eigenes Fahrzeugprofil noch eine Standortfreigabe.
4. Nutze für weitere Geräte jeweils einen freien Platz. Während der Empfang aktiv ist, bleibt der Bildschirm an. Nach dem Wechsel in den Hintergrund trennt die Anzeige die Verbindung. Beim Zurückkehren versucht sie es erneut.
5. Wenn du vorn zunächst Fahrzeugwerte freigegeben hast, aktiviere zusätzlich **Karte teilen** für diesen Platz. Das Bild kann den Standort, die Route und Markierungen zeigen. **Karte ausschalten** beendet die Kartenfreigabe unabhängig von den Fahrzeugwerten. Kehre am Sender ins Cockpit oder zur Vollbildkarte zurück. Ein neues Bild entsteht nur bei sichtbarer Karte und aktuellem GPS. Auf dem Zweitdisplay sind keine eigenen Karten nötig. Ab CAR 1.0.11 füllt die Karte ohne OBD den ganzen Bildschirm aus. Für die höhere Auflösung brauchen beide Handys das Update. Sobald Messwerte eintreffen, erscheinen sie unter der Karte.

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

Der Sender liefert ungefähr einmal pro Sekunde ein JSON-Objekt in UTF-8, abgeschlossen mit LF. Der Empfänger kann einmal pro Verbindung ein Bildformat auswählen. Fahrzeugbefehle sind ausgeschlossen. Es gibt keinen HTTP-Port. Die Datenfelder enthalten keine GPS-Koordinaten, Kennzeichen, FIN, Bluetooth-Adressen, Fahrten oder OBD-Rohdaten. Das optionale Bild enthält den sichtbaren Kartenausschnitt. Der Empfang füllt ausschließlich die Zweitanzeige.

Beispiel mit künstlichen Werten

```json
{"v":1,"online":true,"kmh":50,"rpm":1500,"coolantC":88,"lph":2.5,"l100":5,"estimated":true,"airLph":2.5}
{"v":1,"online":false}
```

Jede Zeile ersetzt die vorherigen Messwerte vollständig. Fehlende Felder bedeuten „kein aktueller Wert“. Eine echte Null bleibt sichtbar. Bei `online=false` nur die Fahrzeugwerte leeren. Das Kartenbild hängt unabhängig davon an `mapLive`. Auch bei `online=false` darf ein Paket ein neues Bild enthalten. Folgepakete mit `mapLive=true` ohne Bild verlängern dessen Lebensdauer nicht. Bei Verbindungsabbruch oder mehr als 3,5 Sekunden ohne Paket die gesamte Anzeige leeren. Nur Version 1 akzeptieren. Die maximale Zeilenlänge ohne LF beträgt 4096 Byte, bei einem Paket mit `mapJpeg` 49152 Byte. Bei älteren Empfängern mit fester 4096-Byte-Grenze die Karte ausgeschaltet lassen.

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
| `mapHd` | Optionales Angebot für eine höhere Auflösung. Das Feld allein erteilt keine Freigabe und sagt nichts über die Aktualität des Bildes aus. |
| `dpf` | Laufende DPF-Regeneration als Wahrheitswert, nur bei bestätigtem Status |
| `lph`, `estimated` | Ausgewählter Kraftstoffdurchfluss in l/h und Kennzeichnung einer Berechnung |
| `l100` | Momentanverbrauch in l/100 km ab 5 km/h |
| `directLph`, `massLph`, `airLph`, `injectionLph` | Verfügbare Einzelwerte in l/h aus direktem Durchfluss, Kraftstoffmasse, Luftmasse plus Lambda oder Einspritzmenge plus Drehzahl |

## Vollbild ab CAR 1.0.11

Ohne aktuelle OBD-Werte zeigt das Zweitdisplay die Karte bildschirmfüllend. Ein Tipp blendet die Bedienelemente ein. Beim Empfang von Fahrzeugwerten wechselt die App zurück zur kombinierten Ansicht.

Sind Karte und Platz freigegeben und fehlen OBD-Werte, bietet der Sender einmal pro Verbindung mit `mapHd=true` ein größeres Bild an. Der Empfänger darf darauf mit genau einem ASCII-Byte antworten, ohne Zeilenumbruch. `P` steht für Hochformat und `L` für Querformat. Ältere Geräte brauchen nicht zu antworten. Ohne gültige Antwort bleiben Bildgröße und Paketgrenzen unverändert. Eine Formatwahl kann weder einen Platz noch die Kartenübertragung freischalten.

Nach der Formatwahl gilt bei Paketen mit Bild eine Obergrenze von 135168 Byte ohne LF. Die JPEG-Daten dürfen höchstens 98304 Byte umfassen, entsprechend 131072 Base64-Zeichen. Erlaubt sind 720 × 1600, 540 × 1200 oder 360 × 800 Pixel im Hochformat und die jeweils vertauschten Maße im Querformat. Der Sender reduziert bei detailreichen Motiven zunächst die JPEG-Qualität und bei Bedarf die Auflösung. Auch nach der Auswahl muss der Empfänger das Standardbild mit 320 × 240 Pixeln akzeptieren, etwa beim Wechsel zur kombinierten Ansicht.

## Ein ESP32 pro Bildschirm

Für diese Schnittstelle eignet sich der [ursprüngliche ESP32 mit Bluetooth Classic](https://docs.espressif.com/projects/esp-idf/en/stable/esp32/api-reference/bluetooth/classic_bt.html). Prüfe vor dem Kauf die [Unterstützung für BR/EDR](https://docs.espressif.com/projects/esp-idf/en/stable/esp32s3/api-guides/bt-architecture/overview.html). Der ESP32-S3 und der C3 unterstützen hier nur Bluetooth LE.

Die Firmware muss den Sender koppeln, per SDP die Dienst-UUID des Platzes auflösen und als Client den verschlüsselten RFCOMM-Kanal öffnen. Eine feste Standard-SPP-UUID genügt dafür nicht. Für die Karte empfiehlt sich PSRAM. Der Sender zeichnet das Bild etwa alle drei Sekunden. `mapJpeg` ist Base64 ohne Zeilenumbruch, maximal 40960 Zeichen, mit einem JPEG von 320 × 240 Pixeln und höchstens 30720 Byte. Vor dem Dekodieren Typ und Maße prüfen. Beim Anzeigen den Hinweis „© OpenStreetMap-Mitwirkende · ODbL“ ergänzen. Ein ESP32 mit Display benötigt passende Firmware für diese Schnittstelle und den jeweiligen Displaycontroller.
