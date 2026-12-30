# Spurfalke CAR am VW Golf 7

Für Navigation und Fahrtenbuch genügt das Android-Gerät mit GPS. Der OBD-II-Adapter liefert zusätzliche Fahrzeugdaten. Welche Sensoren verfügbar sind, hängt auch vom Steuergerät ab.

## Testaufbau

| Komponente | Beim Test verwendet |
| --- | --- |
| Fahrzeug | VW Golf 7 Variant, Baujahr 2015 |
| Motor | 1.6 TDI, 81 kW (110 PS), Motorkennbuchstabe CXXB |
| Smartphone | Samsung Galaxy A71 |
| OBD-II | Bluetooth Classic über das serielle Profil SPP (RFCOMM), Modell noch offen |

## Adapter verbinden

1. Im Stand den Adapter einstecken und die Zündung einschalten. Den Adapter in den Android-Bluetooth-Einstellungen koppeln.
2. In Spurfalke CAR unter **OBD und Sensoren** den gekoppelten Adapter auswählen. Für die VW-Abfragen die VW-Option aktivieren.
3. Das Smartphone ans Ladekabel hängen oder den 5-Minuten-Test starten. Unter **Fahrzeug → Live-Sensoren** prüfen, ob Messwerte eintreffen.

Der [Android-Client](../app/src/main/java/at/mlautner/morlidrive/ObdClient.java) verwendet Bluetooth Classic. Ein reiner BLE-Adapter bietet das dafür benötigte serielle Profil nicht.

## Beobachtungen am Golf

Die folgenden Ergebnisse stammen aus dem [Fahrzeugtest mit CAR 1.0.2, Build 10](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/blob/2753ecfba6da1502a53437489d5c6250cfe7e98f/docs/PRUEFUNG.md#android-car-102--build-10). Sie beziehen sich auf diesen Testaufbau.

| Anzeige | Ergebnis |
| --- | --- |
| Öltemperatur | Über das VW-Kombiinstrument ausgelesen. |
| DPF-Regeneration | Eine laufende Regeneration wurde erkannt. Bei späterem Einstieg zeigt die App nur die beobachtete Mindestdauer. |
| Ladedruck | Aus zwei gemessenen Absolutdrücken berechnet. |
| Tankfüllstand | Noch offen. Der aus dem Datenblock `22 22B0` abgeleitete Wert war größer als der Tankinhalt und wurde verworfen. Ein Strich bedeutet daher nicht „Tank leer“. |

[Zurück zu den Downloads](../README.md) · [Prüfprotokoll der veröffentlichten Version](PRUEFUNG.md)
