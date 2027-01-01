# Prüfung von Spurfalke

## Android CAR 1.0.17 · Build 43

258 Android-Unit-Tests und die fünf Java-Testprogramme bestanden. Android Lint meldete 0 Fehler und 89 Warnungen. A53 und A71 erhielten die signierte Version als Update. Ein lokal erstelltes Testpaket wurde auf beiden Geräten in eine isolierte Bibliothek importiert, erneut zusammengeführt und mit den Quelldaten verglichen. Klangregler, Anlässe, Intervalle und alle Audio-Prüfsummen stimmten überein. Die vorhandenen Bibliotheken blieben unverändert. APK und Quellstand enthalten keine Aufnahmen und keine Sprachpakete.

Die Tests simulieren die Farbauswahl und Priorität der Fahrzeugsignale, prüfen die Startbedingungen der Kamera, die Aufbewahrung ausstehender Clips und den Abbruch eines Übertragungsvorgangs. Die automatische Aufnahme während einer Fahrt, der Upload auf das echte NAS im Heim-WLAN und die Farbsignale bei realen Fahreingriffen stehen noch aus.

## Android CAR 1.0.16 · Build 42

Alle 251 Android-Unit-Tests und die fünf Java-Testprogramme bestanden. Android Lint meldete 0 Fehler und 88 Warnungen. Die signierte APK trägt dieselbe Signatur wie Build 41. Die Prüfung der APK und des Quellstands ergab keine mitgelieferten Audiodateien.

Auf einem Galaxy A71 und einem Galaxy A53 wurde die reguläre App von Build 41 auf 42 aktualisiert. Die vorhandenen Aufnahmen waren weiterhin in der Bibliothek sichtbar. Auf beiden Geräten wurden der Hauptschalter aus- und wieder eingeschaltet, ein eigenes Intervall gespeichert, der Modus **Entspannt · 10–15 Min.** erneut gewählt und die sechs Anlässe geprüft.

Die automatisierten Tests decken unter anderem die getrennten Schalter für Sprüche und Navigation, die Pause einzelner Einträge, feste und zufällige Intervalle, Wartezeiten bei Stillstand und die Auswahl ohne Wiederholung ab. Die Prüfung der Fahrzeit und der verpassten Abbiegungen erfolgte mit simulierten Fahrdaten. Eine Probefahrt mit Build 42 steht aus.

Die gleichzeitige Aufnahme mit zwei Kameras und die neuen Messwerte für 4Motion und ABS wurden an unterstützter Hardware noch nicht bestätigt. [Hinweise zu Diagnose und Cockpit-Symbolen](HARDWARE.md#symbole-im-cockpit)

## Android CAR 1.0.10 · Build 35

Die signierte APK lief als Update auf Galaxy A71 und Galaxy A53. Bei beiden Geräten stimmte die installierte Datei mit der lokalen APK überein. Das A71 hatte einen OBD-Adapter eingerichtet, bekam aber keine Fahrzeugdaten. Mit freigegebener Karte und aktuellem GPS zeigte das A53 auf Platz 1 „Karte live · OBD offline“. Der Kartenausschnitt mit Positionspfeil blieb über mehrere Bildwechsel sichtbar. Die Messfelder waren ausgeblendet.

Alle 224 Android-Unit-Tests und die separaten Java-Tests bestanden. Die neuen Tests prüfen die Karte vor, während und nach dem Empfang von OBD-Werten, den Widerruf, ungültige Bilder und die Zeitgrenzen für Bild und Verbindung. Der Wechsel zu echten Fahrzeugwerten und der Sendebetrieb ohne eingerichteten Adapter wurden auf den beiden Handys nicht erprobt.

## Android CAR 1.0.9 · Build 34

Alle 222 Android-Unit-Tests und die separaten Java-Tests bestanden. Die neuen Tests prüfen die Vorschau, das Verwerfen und Speichern der Auswahl, individuelle Farben und schnelle Tabwechsel. Nach abgebrochenen Übergängen bleibt nur die zuletzt gewählte Seite sichtbar.

Für die [Vorschauen](android-1.0.9/) liefen zusätzlich drei lokale Tests mit der Österreich-Karte und ein Test des Zweitdisplays. Der [animierte Tabwechsel](android-1.0.9/tabwechsel.gif) zeigt 52 Einzelbilder aus dem Android-Testlauf. Beim Zweitdisplay übernahm der Empfänger das Kartenbild des simulierten Cockpits mit Beispieldaten. Nach einem Offline-Paket verschwand das Kartenbild wieder. Der Test lief lokal ohne Bluetooth-Verbindung zu einem echten Fahrzeug. Zum Zeitpunkt des Tests war auf beiden Geräten 1.0.8 installiert.

Android Lint meldete 0 Fehler und 88 Warnungen. Eine Warnung betrifft den fehlenden Standardkonstruktor von `TabDock` für die Layoutvorschau. Die App erzeugt die Leiste im Java-Code. Die Release-APK bestand die Prüfungen mit `apksigner` und `zipalign`. Paketname und Signaturzertifikat stimmen mit 1.0.8 überein.

## Android CAR 1.0.8 · Build 33

Alle 220 Android-Unit-Tests und die separaten Java-Tests bestanden. Drei zusätzliche lokale Durchläufe mit einer Mapsforge-Karte von Österreich zeigten Graz bei Tag und bei Nacht im Hochformat sowie bei Nacht im Querformat. Die [Vorschauen](android-1.0.8/) stammen aus dem Android-Testlauf mit simulierten Fahrwerten.

Die signierte APK wurde auf einem Galaxy A71 und einem Galaxy A53 als Update installiert. Versionscode und SHA-256 der installierten APKs stimmten mit dem Build überein. Das A53 meldete im Zweitdisplay über Platz 1 „Verbunden · wartet auf OBD“. Die Übertragung von Livewerten und Kartenbild blieb ohne aktuelle OBD-Daten ungeprüft.

Die Tests prüfen den Wechsel zwischen den drei Tabs, die Einstellungssuche, die bisherigen Akzentfarben pro Fahrzeug und die Wahl der detaillierten Tageskarte. Android Lint meldete 0 Fehler und 90 Warnungen. Davon betreffen zwei die im CAR-Build ungenutzten Startsymbole für Motorcycle und LKW und eine den direkt im Code hinterlegten Text für die Tageskarte.

Die signierte CAR-APK enthält beide Kartenstile. Paketkennung und Signaturzertifikat stimmen mit 1.0.7 überein. Die Prüfungen mit `apksigner` und `zipalign` waren erfolgreich.

## Android CAR 1.0.7 · Build 32

- Die Tests simulieren eine beim Einschalten noch unvollständige OBD-Sensorliste und eine verspätete Antwort des Kombiinstruments. Nach einem Ausfall kamen am Fahrzeug ohne Neustart der App alle 31 zuvor erkannten Kennungen wieder. Davon waren 24 dekodiert und sieben nur als Rohdaten verfügbar. Die Öltemperatur aus dem Kombiinstrument kam später zurück. Zwei frühe Wiederholungen für diesen Fall sind separat getestet.
- Die VW-Kennung 22B0 ist beim Golf VII Diesel bislang nur ein Prüfwert. Die Zuordnung zu Millilitern ist unbestätigt. Eine lokale Referenz und die Prozentanzeige für einen frischen Prüfwert werden mit der Schätzung verglichen. Die Tests prüfen den Ablauf nach 45 Sekunden, unplausible Werte und die unveränderte Restreichweite.
- Das Zweitdisplay überträgt den experimentellen Prozentwert bei aktiver Freigabe separat von der Schätzung. Die feste Testmenge bleibt lokal. Beim Test der Bluetooth-Freigabe mit einem Galaxy A71 und einem Galaxy A53 erschienen die Fahrzeugwerte und nach gesonderter Freigabe der Kartenausschnitt. Weitere gleichzeitige Empfänger und ESP32-Hardware wurden nicht im Auto getestet.

## Android CAR 1.0.2 · Build 20 und 21

Auf dem Galaxy A71 lagen für zwei abgeschlossene Fahrten Luftmasse und gemessenes Breitband-Lambda an denselben GPS-Punkten vor. Der direkte Kraftstoffdurchfluss fehlte. Das Taxometer kennzeichnet die daraus abgeleiteten Verbrauchswerte als Schätzungen. Bei der Fahrt mit aktiver DPF-Regeneration und auf kurzen Strecken ist ein Vergleich mit dem längerfristigen Tankbuchschnitt besonders wichtig. Ein Abgleich mit dem Bordcomputer steht aus.

Die Tests prüfen den nach Strecke gewichteten Verbrauch, Standzeiten, Zeitlücken, fehlende Messwerte, die getrennte Auswertung pro Fahrzeug und die Übereinstimmung von Einzelkosten und der Gesamtschätzung bei gemischten Datenquellen. Ein Test verwendet zwei ausreichend gemessene Fahrten und eine Fahrt ohne Verbrauchsdaten. Die eigene Angabe zählt nur für die nicht abgedeckte Strecke.

## Android CAR 1.0.2 · Build 15 bis 19

Für Build 19 bestanden alle 180 lokalen Android-Tests und die separaten Java-Tests. Android Lint meldete 0 Fehler und 87 Warnungen.

Auf dem Galaxy A71 zeigten die Fahrten im laufenden Monat Einzelbeträge und eine getrennte Monatsübersicht. Fehlender Verbrauch war als Teilbetrag kenntlich. Nach Eintragen eines vorläufigen Verbrauchs zeigte das Tankbuch die Spritkosten pro 100 km. Die Vorschau im Taxometer rechnete den Jahresbetrag in Cent pro Kilometer um.

Der Abruf hat ältere Dokumente ohne Fahrzeug-Tag gefunden. Unvollständige OCR-Daten ließen sich auf dem A71 anhand der ersten Belegseite in der Preisübersicht ergänzen. Ein vorübergehender Verbindungsausfall ließ die vorherige Auswertung unverändert. Persönliche Belege und Fahrzeugeingaben sind nicht Teil der Tests.

Die automatischen Tests prüfen sechs Sorten, die Gewichtung nach Litern, die Trennung von Heizöl und Fahrzeugkosten, doppelte Dokumente, abgebrochene Abrufe, Belege mit fehlendem Text, die Zuordnung zum Fahrzeug und die Hochrechnung der Jahreskilometer.

## Android CAR 1.0.2 · Build 13 und 14

Für Build 14 bestanden alle 173 lokalen Android-Tests und die separaten Java-Tests. Android Lint meldete 0 Fehler und 87 Warnungen. Die signierte Aktualisierung und der Kaltstart auf dem A71 waren erfolgreich.

Auf dem Galaxy A71 war die neue Schnellaktion **Taxometer** im Hochformat direkt neben **Fahrzeug** sichtbar. Das leere Kostenprofil zeigte die letzte Fahrt ohne erfundenen Preis an. Die Eingabemaske ließ sich öffnen und ohne Speichern verlassen. Nach dem Abstellen des Fahrzeugs meldete der Dienst keine aktive Aufzeichnung.

Mit Testdaten aus zwei Volltankungen und einer Teilbetankung ergeben sich 6,0 l/100 km bei einem gewichteten Preis von 1,60 €/l. Mit Öl, Service, weiterer Wartung und Fixkosten sind das 0,206 €/km laufende Kosten. 6.000 € Wertverlust auf 40.000 km ergeben zusätzlich 0,150 €/km, zusammen 35,60 €/100 km. Die Tests prüfen außerdem leere Felder, Ersatzwerte, Fahrzeugwechsel, das Speichern von Intervallen und die Eingabe von Tausenderpunkten.

Bei simulierten 130 km/h liegen die Übergänge vor der Ausfahrt bei rund 1.010, 540 und 250 Metern. Ein Test der Android-Animation prüft Zoom in beide Richtungen, eine feste Kartenmitte und den Abbruch durch manuelle Bedienung. Die Prüfung während der Fahrt steht aus.

## Android CAR 1.0.2 · Build 12

51 gezielte Android-Tests sowie die Java-Tests bestanden. Geprüft wurden der größere Kartenpuffer im Hoch- und Querformat, der Platzbedarf der Kacheln bei versetzter Mitte, das Vorladen der nächsten Zoomstufe, die stufenweise Annäherung an eine Ausfahrt bei simulierten 130 km/h und das Fahrtende ohne weitere GPS- oder OBD-Ereignisse. Die Probefahrt mit automatischem Zoom steht aus.

## Android CAR 1.0.2 · Build 11

Alle 163 lokalen Android-Tests, die separaten Java-Tests und der Android-Build auf GitHub bestanden. Android Lint meldete 0 Fehler und 87 Warnungen. Die zusätzliche Warnung betrifft den fehlenden XML-Konstruktor der direkt im Java-Code erzeugten Kachelansicht.

Die Tests für das Anordnen prüfen die Vorschau, den Abbruch, das Ablegen, breite Kacheln, Tacho-Einstellungen, vorübergehend fehlende Sensoren und getrennte Reihenfolgen für zwei Fahrzeuge und beide Ansichten. Nach dem signierten Update auf dem Galaxy A71 ließ sich die Drehzahl in **Meine Anzeigen** im Querformat per langem Druck verschieben. Im Hochformat blieb die Reihenfolge erhalten. Die Kachel ließ sich über eine Zeilengrenze zurückziehen.

Bei der Installation war die Zündung bereits aus. Die Abfrage 22 100C ist mit einer simulierten Antwort abgedeckt. Die Prüfung dieses Tankwerts am Fahrzeug steht aus.

## Android CAR 1.0.2 · Build 10

Das Galaxy A71 zeigte beim Wiedereinstieg in eine laufende DPF-Regeneration die beobachtete Mindestdauer. Die Live-Historie erhielt im Fahrbetrieb Ladedruckwerte aus zwei gemessenen Absolutdrücken. Nach gezielter Flusssteuerung des Adapters kam der Block 22 22B0 vollständig an. Das für andere Fahrzeuge dokumentierte Feld überstieg bei diesem Golf das eingestellte Tankvolumen und wurde verworfen. Die Öltemperatur war wieder verfügbar. 41 gezielte Tests und die separaten Java-Tests bestanden.

## Android CAR 1.0.2 · Build 8 und 9

Die signierten Updates auf dem Galaxy A71 haben die OBD-Verbindung wiederhergestellt. Die Statuskarte in den Live-Sensoren zeigte den inaktiven DPF und den fehlenden Status des NOₓ-Speicherkats getrennt. Beim Anfahren wechselte das DPF-Signal auf aktiv. Der Ölwert blieb verfügbar. Keine der fünf kurzen VW-Tankabfragen lieferte einen gültigen Füllstand. Auch die Antwort auf 22 22B0 ergab noch keinen verwertbaren Wert.

Für Build 8 bestanden 155, für Build 9 alle 158 lokalen Tests. Sie decken unter anderem den zeitlichen Ablauf der Regeneration, abweichende Adressen, abgelehnte Leseabfragen und die getrennte Auswertung von Lambda und Spannung ab. Die separaten Java-Tests bestanden. Android Lint meldete 0 Fehler und 86 Warnungen.

## Android CAR 1.0.2 · Build 7

Auf dem Galaxy A71 blieb die laufende Fahrt beim Update erhalten. In der Zwischenansicht hatten mehr als 99 % der GPS-Punkte ab 3 km/h mindestens einen OBD-Wert. Das ist eine Stichprobe. Während des Neustarts können sowohl GPS- als auch OBD-Punkte fehlen.

Die Live-Ansicht zeigte drei Abgastemperaturen, zwei Temperaturen am Ladeluftkühler, eine Kühlmitteltemperatur und die gemeldete Partikelfilter-Regeneration. Das Fahrzeug meldete über 01 4F einen Lambda-Messbereich bis 32. Das Kombiinstrument lieferte Öltemperatur und lehnte die Tankabfragen 22 2206 und 22 229A ab. Die Live-Ansicht zeigte deshalb den früheren Tankstart als Hinweis und keinen aktuellen Prozentwert.

152 lokale Tests bestanden ohne Auslassungen, einschließlich der Prüfung der Sensorbits und der mehrteiligen Antworten mit Füllbytes. Die separaten Java-Tests bestanden. Android Lint meldete 0 Fehler und 86 Warnungen.

## Android CAR 1.0.2 · Build 6

Auf dem Galaxy A71 ließ sich die signierte Version von Build 4 über Build 5 auf Build 6 aktualisieren. Fahrzeugprofil, Tankgröße, manueller Startwert und die gespeicherte Fahrt blieben erhalten. Die VW-Leseoption wurde im aktiven Profil eingeschaltet. Bei fehlendem Messwert erscheint der frühere Tankstart nur als Hinweis. Der Verlauf erhält daraus keinen Messpunkt.

Die Auswertung einer unter Build 4 aufgezeichneten Fahrt zeigte vor dem automatischen Fahrtende fälschlich keine OBD-Daten. Nach Fahrtende waren 24 Messgrößen vorhanden. Build 6 zeigte bei derselben Fahrt für alle GPS-Punkte ab 3 km/h mindestens einen OBD-Wert. Einzelne Sensoren haben Lücken. Für Tank, Öl und direkten Verbrauch waren keine Standardwerte gespeichert. Die Prüfung dieses Datensatzes belegt die Auswertung vorhandener Messwerte. Für den Vergleich der neuen Abfrageintervalle ist eine neue Fahrt erforderlich.

In einer neuen Fahrzeugverbindung meldete Build 6 alle 31 angekündigten Datenkanäle. 24 wurden numerisch ausgewertet. Für 13, 41, 4F, 67, 77, 78 und 8B lagen Hexdaten vor. Die Motoröltemperatur kam über das VW-Kombiinstrument. Das Kombiinstrument lehnte die Tankabfrage 22 2206 ab. Die App kennzeichnete den berechneten Verbrauch als Schätzung. Ein unabhängiger Vergleich mit dem Bordcomputer steht aus.

Alle 150 lokalen Tests mit Offline-Daten bestanden ohne Auslassungen. Auch die separaten Java-Tests waren erfolgreich. Android Lint meldete 0 Fehler und 86 Warnungen. Geprüft wurden unter anderem die Vorschau vor Fahrtende, die Beschränkung des CSV-Exports auf abgeschlossene Fahrten, unterschiedlich skalierte Messwerte aus 01 4F und 01 50, der Umgang mit fehlenden und widersprüchlichen Antworten sowie zeitversetzte GPS- und OBD-Daten. Die Dieselannahme bei gemeldeter Selbstzündung wird ausschließlich zur gekennzeichneten Verbrauchsschätzung verwendet.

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
