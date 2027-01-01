# Spurfalke CAR am VW Golf 7

Für Navigation und Fahrtenbuch genügt das Android-Gerät mit GPS. Der OBD-II-Adapter liefert zusätzliche Fahrzeugdaten. Welche Sensoren verfügbar sind, hängt auch vom Steuergerät ab.

## Testaufbau

| Komponente | Beim Test verwendet |
| --- | --- |
| Fahrzeug | VW Golf 7 Variant, Baujahr 2015 |
| Motor | 1.6 TDI, 81 kW (110 PS), Motorkennbuchstabe CXXB |
| Smartphone | Samsung Galaxy A71 |
| OBD-II | **Vgate iCar Pro 2S** über Bluetooth Classic (SPP/RFCOMM) |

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

## Golf VII 4Motion ab CAR 1.0.12

Unter **Einstellungen → Diagnose → 4Motion · Diagnose und Ölwechsel** im Golf-VII-Dieselprofil nur bei vorhandenem Allrad verwenden. Der Vgate iCar Pro 2S ist für die bisherige Bluetooth-Verbindung erprobt. Die Abfragen für J492 und ABS sind am Fahrzeug noch zu bestätigen. Die Funktion ist in der normalen CAR-App enthalten und verwendet deren OBD-Verbindung.

1. Im Stand Zündung einschalten und aktuelle Live-Sensordaten abwarten. Die 4Motion-Abfrage hat eine eigene Starttaste und ist unabhängig von der Tank- und Öloption.
2. **Allrad und ABS auslesen** prüft beide Fehlerspeicher. Eine fehlende Antwort lässt den Zustand offen. Auch ohne gespeicherten Fehler kann die Kraftübertragung gestört sein.
3. **Messreihe starten** fragt bis zu 60 Sekunden lang weitere Werte im Wechsel mit der normalen OBD-Abfrage ab. Das Zeitfenster ist keine feste Abtastrate. Bei einer Messfahrt das Telefon erst im Stand wieder bedienen. Kein absichtliches Durchdrehen der Räder.
4. Ergebnis vor dem Schließen über **Bericht kopieren** sichern. Die Messreihe wird im Dialog gehalten und nicht ins Fahrtenbuch geschrieben. Das letzte Servicedatum bleibt pro Fahrzeug gespeichert. Das Fenster zeigt den Termin nach drei Jahren an.

### Symbole im Cockpit

Unter **Einstellungen → Diagnose → Symbole im Cockpit** lassen sich die beiden Signalquellen pro Golf-VII-Dieselprofil getrennt einschalten. Beide Optionen sind zunächst aus. Bei fehlenden oder mehr als drei Sekunden alten Werten steht neben dem Symbol ein Fragezeichen. Die Leiste verwendet keine gespeicherten Fehlercodes zur Erkennung von Eingriffen.

| Symbol | Meldung |
|---|---|
| ESP gelb | Stabilitätseingriff |
| TC gelb | ASR-Anforderung |
| ABS gelb | ABS-Bremsung |
| 4×4 in Akzentfarbe | Vorläufig zugeordnete Haldex-Ansteuerung über 0 %. Die tatsächliche Kraftübertragung bleibt offen. |

Die drei gelben Anzeigen nutzen die Meldung ESP_21 aus [opendbc für VW MQB](https://github.com/commaai/opendbc/blob/master/opendbc/dbc/vw_mqb.dbc) mit [Prüfsumme und laufendem Zähler](https://github.com/commaai/opendbc/blob/master/opendbc/car/volkswagen/mqbcan.py). Die [Lizenz](../app/src/main/assets/LICENSE-opendbc.txt) ist in der APK enthalten. Der Adapter hört dafür in kurzen Zeitfenstern auf die CAN-ID 0x0FD. Die normalen OBD-Abfragen laufen dazwischen. Das Gateway kann den Empfang verhindern und kurze Eingriffe können zwischen den Zeitfenstern liegen. Nach drei leeren Versuchen wartet die App eine Minute bis zur nächsten Stichprobe. Die Anzeigen sind experimentell. Für die Fahrt sind die Instrumente des Fahrzeugs maßgeblich.

### Messwertquellen und Grenzen

Die App sendet ausschließlich feste Leseabfragen (UDS 19 02 FF und 22). Keine Fehlerlöschung, Stellglieddiagnose oder Anpassung. Der Adapter wird nach der Abfrage zurückgesetzt. Bei fehlgeschlagener Wiederherstellung wird die Verbindung neu aufgebaut. Die vier Raddrehzahlen werden zeitlich versetzt gelesen. Weder Drehzahldifferenz noch Strom ergeben eine prozentuale Kraftverteilung.

Die Zuordnung der Messwerte basiert auf Daten von [OBDb](https://github.com/OBDb) unter [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Die hier ausgewählten und an die deutsche Anzeige angepassten Signalzuordnungen stehen unter derselben Lizenz.

- [Golf](https://github.com/OBDb/Volkswagen-Golf/blob/main/signalsets/v3/default.json) · ABS 713/77D, 1800–1803 für Modelljahre bis 2020.
- [Tiguan](https://github.com/OBDb/Volkswagen-Tiguan/blob/main/signalsets/v3/default.json) und [Audi S3](https://github.com/OBDb/Audi-S3/blob/main/signalsets/v3/default.json) · 70F/779, 2BE6, 2BE7 und 2BE9 als vorläufige Zuordnung. Vor einer technischen Bewertung gegen das konkrete Steuergerät mit einem Werkstattgerät vergleichen. Fehlende, unvollständige oder unplausible Werte erscheinen als Strich.
