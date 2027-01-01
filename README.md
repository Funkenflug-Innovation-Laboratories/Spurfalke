# Spurfalke

Offline-Navigation, Fahrtenbuch und Fahrzeugdaten für Android. Die drei Editionen speichern Fahrzeuge, Fahrten und Karten getrennt. Der [iPhone-Prototyp](ios/README.md) nutzt [denselben Fahrzeugkatalog](vehicles/catalog.json).

**Welche Version soll ich installieren?** Für einen Pkw nimm die **CAR-APK** aus der Tabelle. Für Navigation und Fahrtenbuch reicht das Smartphone. Für Live-Daten aus dem Auto brauchst du zusätzlich einen passenden OBD-II-Adapter.

[Getestete Hardware und Einrichtung](docs/HARDWARE.md) · [Bedienung](#bedienung-und-navigation) · [Umstieg von CAR Test](#wechsel-von-der-android-testversion)

## Android-Downloads

| Signierte APK | Einsatz |
| --- | --- |
| [CAR 1.0.17](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/download/v1.0.17/Spurfalke-CAR-1.0.17.apk) | Pkw mit GPS und optionalem OBD-Adapter |
| [Motorcycle 1.0.1](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/download/v1.0.1/Spurfalke-Motorcycle-1.0.1.apk) | GPS und Tankbuch ohne Bluetooth-OBD |
| [LKW 1.0.1](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/download/v1.0.1/Spurfalke-LKW-1.0.1.apk) | Testversion mit GPS und Standard-OBD |

Alle Editionen nutzen das Pkw-Profil. Die Routenplanung prüft keine Lkw-Beschränkungen, Fahrzeughöhe oder Gewichtsgrenzen.

Mit **0°** richtest du die Karte in Fahrtrichtung aus. Die Karte hält die Position beim Einblenden der Leisten. CAR fragt fehlende Tank- und Ölwerte erneut ab. Welche Werte ankommen, hängt vom Fahrzeug und vom OBD-Adapter ab.

[Versionshinweise](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/tag/v1.0.17) · [SHA-256 CAR](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/download/v1.0.17/SHA256SUMS.txt) · [SHA-256 Motorcycle und LKW](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/download/v1.0.1/SHA256SUMS.txt) · [Testergebnisse](docs/PRUEFUNG.md) · [Alle Releases](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases)

## Android CAR 1.0.17 · Build 43

### Sprachpakete

Unter **Einstellungen → Karte und Navigation → Voice Lines und Stimmen → Sprachpaket übertragen** kannst du ein ZIP exportieren und auf einem anderen Gerät importieren. Es enthält Texte, Audio, Stimmwahl, Lautstärke, Tempo, Tonhöhe, Pausen, Anlässe und das Fahrintervall. Die ZIP-Datei ist unverschlüsselt. Bewahre sie privat auf. Sprachdienste müssen auf dem anderen Handy separat installiert sein.

**Ergänzen** aktualisiert bekannte Einträge anhand ihrer Kennung. Andere Einträge bleiben erhalten. **Ersetzen** ersetzt nach Rückfrage die ganze Bibliothek. Beide Varianten übernehmen die Spruch-Einstellungen. Der allgemeine Schalter für die Navigation bleibt auf dem Zielgerät unverändert.

### Dashcam

Unter **Fahren → Dashcam** ist die Frontkamera vorgewählt, sofern verfügbar. **Automatisch bei jeder Fahrt** ist zunächst aus. Bei aktivierter Automatik startet die Aufnahme, sobald eine Fahrt erkannt wird und Spurfalke im Vordergrund ist. Bei Fahrtende stoppt die automatische Aufnahme. Ein manueller Stopp bleibt für den Rest dieser Fahrt wirksam.

Richte unter **Einstellungen → Verbindungen → Automatische NAS-Sicherung** das Heim-WLAN und den SMB-Zugang ein. Schalte dann **Alle neuen Clips aufs NAS** in der Dashcam ein. Die App legt die MP4-Dateien im Unterordner **Dashcam** ab. Der Name enthält Datum, Uhrzeit in UTC, Kameraseite und eine Kennung. Die Videos sind ohne Ton und für Personen mit Leserechten im Ordner abspielbar.

Bei fehlender Verbindung bleiben die Clips lokal und warten auf das gespeicherte WLAN ohne VPN. Nach dem Rücklesen und der Prüfsummenkontrolle gilt wieder der normale Dreierpuffer je Kamera. Geschützte Clips bleiben erhalten. Bei wenig Speicher stoppt die Aufnahme. Mit **NAS erneut versuchen** kannst du die Übertragung erneut einplanen.

### Blinkender Rahmen

Im Golf-VII-Dieselprofil unter **Einstellungen → Diagnose → Symbole im Cockpit** die passenden Messwertabfragen und den Rahmen aktivieren. Bei mehreren Meldungen hat ABS Vorrang vor ESP und Allrad. Bei fehlenden oder veralteten Signalen bleibt der Rahmen aus. Die Messwerte sind experimentell. Grün zeigt eine gemeldete Haldex-Ansteuerung an. Die tatsächliche Kraftverteilung ist daraus nicht ablesbar.

Vorschauen mit simulierten Signalen · [Allrad](docs/android-1.0.17/allrad.png) · [ESP](docs/android-1.0.17/esp.png) · [ABS](docs/android-1.0.17/abs.png)

## Android CAR 1.0.16 · Build 42

Unter **Einstellungen → Karte und Navigation → Voice Lines und Stimmen** steuerst du die Sprüche und die Sprach-Engine. Die zufälligen Sprüche sind bei einer Neuinstallation aus. Die APK enthält keine Sprachaufnahmen. Du kannst Texte mit einer installierten Sprach-Engine vorlesen lassen oder eigene Audiodateien importieren.

| Du möchtest … | So geht’s |
| --- | --- |
| Alle automatischen Sprüche und Pausenansagen abschalten | **Automatische Sprüche** ausschalten. Navigationshinweise und Hörproben bleiben unverändert. |
| Nur die zufälligen Sprüche abschalten | Unter **Unterwegs** die Option **Aus** wählen. |
| Die Häufigkeit festlegen | Unter **Unterwegs** eine Zeitspanne wählen oder unter **Eigenes Intervall** zwei Werte von 1 bis 180 Minuten eintragen. Zwei gleiche Werte ergeben einen festen Abstand. |
| Einen Anlass abschalten | **Anlässe auswählen** öffnen. Fahrtbeginn, lange Fahrt, Stop-and-go, verpasste Abbiegung, Ankunft und Tankvorgang lassen sich einzeln schalten. |
| Einen Spruch pausieren | Eintrag öffnen, **Diesen Spruch automatisch abspielen** ausschalten und speichern. Die Zuordnungen bleiben erhalten. |

**Eigene Sprüche einrichten**

1. Tippe auf **Neue Voice Line** oder **Audiodatei importieren**. Für eine Aufnahme gelten maximal 60 Sekunden und 12 MB. Die importierte Kopie bleibt im privaten App-Speicher. Beim Löschen bleibt das Original erhalten.
2. Stelle Lautstärke, Tempo und Tonhöhe ein. Für Texte kannst du zusätzlich die Sprach-Engine und eine installierte Stimme auswählen. Mit **Anhören** testest du den Klang.
3. Wähle **Unterwegs** oder einen oder mehrere Anlässe aus und speichere den Eintrag. Ohne Auswahl ist er nur manuell abspielbar. Für automatische Ansagen müssen auch die allgemeinen Sprachansagen aktiviert sein.

**Entspannt** wählt ab dem ersten zufälligen Spruch jeweils 10 bis 15 Minuten Fahrzeit. Unter 8 km/h pausiert der Zähler. Die Zufallsauswahl spielt alle passenden Einträge vor der nächsten Runde. Bei festen Anlässen wechseln sie sich der Reihe nach ab. Navigation hat Vorrang und kann die Wiedergabe verzögern. Ein Zweitdisplay, das gerade Daten empfängt, bleibt bei automatischen Sprüchen stumm.

### Weitere Änderungen seit 1.0.10

- **Zweitdisplay** zeigt die Karte ohne OBD-Werte im Vollbild und unterstützt höhere Auflösungen. [Einrichtung und Bluetooth-API](docs/BLUETOOTH-API.md)
- **Dashcam** nimmt nach manuellem Start lokal und ohne Ton auf. Die App behält pro Kamera drei abgeschlossene ungeschützte Clips und den laufenden Abschnitt. **Szene sichern** schützt den laufenden und den vorherigen Abschnitt. Zwei Kameras gleichzeitig sind nur auf unterstützten Geräten verfügbar.
- **Diagnose** bündelt die Fehlercodes. Für den Golf VII Diesel mit 4Motion stehen zusätzliche Abfragen und optionale Cockpit-Symbole zur Verfügung. Die Zuordnung der Live-Signale ist experimentell. [Hardware und Grenzen](docs/HARDWARE.md#symbole-im-cockpit)
- **Pausenempfehlung** kann nach zwei Stunden Fahrt oder zehn Minuten Stop-and-go eine Ansage auslösen. Beide Anlässe lassen sich separat abschalten.

## Android CAR 1.0.10 · Build 35

Installiere CAR 1.0.10 auf beiden Handys. Das Zweitdisplay zeigt die freigegebene Karte auch ohne OBD-Verbindung. Wenn keine Fahrzeugwerte ankommen, nimmt die Karte die ganze Breite ein. Sobald Messwerte vorliegen, erscheinen sie automatisch darunter.

Aktiviere auf dem vorderen Handy **Einstellungen → OBD und Sensoren → OBD teilen und Zweitdisplay → Karte teilen** für den jeweiligen Platz. Ohne eingerichteten Adapter gibt es dort **Eigene Karte ohne OBD senden**. Lass die Cockpit- oder Vollbildkarte mit aktuellem GPS sichtbar. Das Bild kann Standort, Route und Markierungen enthalten. [Einrichtung und Bluetooth-API](docs/BLUETOOTH-API.md)

## Android CAR 1.0.9 · Build 34

Unter **Einstellungen → Theme-Manager** kannst du **Minze**, **Graphit**, **Aprikose** oder **Flieder** mit **Glas** oder **Matt** kombinieren. Glas setzt auf leicht durchscheinende Flächen und feine Lichtkanten. Die Karte bleibt scharf.

Tippe in der Vorschau auf **Fahren**, **Tanken** oder **Einstellungen**. Die Seiten gleiten nebeneinander, die Markierung in der unteren Leiste wandert mit. Wähle **Sanft** (340 ms), **Kurz** (190 ms) oder **Aus**. Sind Animationen in Android abgeschaltet, wechselt die App direkt.

**Übernehmen** speichert die Auswahl für alle Fahrzeugprofile auf diesem Gerät. Mit **Zurück** verwirfst du die Vorschau. Eigene Farbzuweisungen und Warnfarben bleiben erhalten. Soll das GPS-Tempo dem Theme folgen, wähle unter **Cockpit und Bedienung → Cockpit gestalten → Akzentfarbe** die Option **Wie im Theme-Manager** und unter **Farben und Tempoanzeige → GPS-Tempo** die Option **Standard**.

Die Vorschauen mit Beispieldaten zeigen den [Tabwechsel](docs/android-1.0.9/tabwechsel.gif) und den Theme-Manager in [Minze](docs/android-1.0.9/theme-manager.png) und [Flieder](docs/android-1.0.9/flieder.png). Vergleiche das Cockpit in [Minze](docs/android-1.0.9/cockpit.png) und [Flieder](docs/android-1.0.9/cockpit-flieder.png) oder schau dir das [Zweitdisplay](docs/android-1.0.9/zweitdisplay.png), das [Querformat](docs/android-1.0.9/querformat.png), das [Tankbuch](docs/android-1.0.9/tanken.png) und die [Einstellungen](docs/android-1.0.9/einstellungen.png) an.

## Android CAR 1.0.8 · Build 33

Das Cockpit hat jetzt einen dunkelgrauen Hintergrund und größere Tempoziffern. Minze ist die neue Standardfarbe für das GPS-Tempo. Gespeicherte Farben bleiben erhalten. Die Akzentfarbe des Fahrzeugs änderst du unter **Einstellungen → Cockpit und Bedienung → Cockpit gestalten**. Individuelle Farben für Menüs, Tacho und Karte findest du daneben unter **Farben und Tempoanzeige**.

Die Tageskarte hebt Straßen hervor und zeigt weniger Symbole. Für die bisherige Darstellung der Offline-Vektorkarte aktiviere unter **Ansicht** die Option **Detaillierte Tageskarte mit allen Symbolen**. Die Nachtkarte verwendet Grautöne für Gebäude und Nebenstraßen. Die Umschaltung per Lichtsensor bleibt verfügbar.

Unter **Tanken** stehen die Durchschnittspreise der letzten 30 und 365 Tage nebeneinander, sobald Preise vorliegen. **Tankvorgang erfassen** öffnet die Eingabe. Die Paperless-Aktionen stehen in einem eigenen Abschnitt.

Die Android-Vorschauen zeigen Beispieldaten im [Cockpit bei Tag](docs/android-1.0.8/tag.png), [bei Nacht](docs/android-1.0.8/cockpit.png) und [im Querformat](docs/android-1.0.8/querformat.png). Weitere Ansichten sind die [Einrichtung](docs/android-1.0.8/start.png), das [Tankbuch](docs/android-1.0.8/tanken.png) und die [Einstellungen](docs/android-1.0.8/einstellungen.png).

## Android CAR 1.0.7 · Build 32

Im Cockpit und in der Tankkachel steht der zweite Prozentwert beim Golf VII Diesel direkt bei der Schätzung. **Test** zeigt, was der frische Prüfwert 22B0 bedeuten würde, falls das Feld Milliliter enthält. Die Einheit ist unbestätigt. **Ref.** kennzeichnet eine feste Testmenge. Im Tankmenü lässt sie sich pro Fahrzeug in Litern eingeben oder löschen. Mit aktivierter VW-Abfrage erscheint die Referenz, solange kein gültiger Prüfwert vorliegt. Ein Tipp auf die Tankanzeige zeigt die Differenz in Prozentpunkten (Vergleichswert minus Schätzung).

Tankstand und Restreichweite sind zusammen sichtbar. `≈` kennzeichnet Schätzungen. Die Reichweite verwendet den gemeldeten Füllstand oder die Schätzung anhand von Tankdaten und Durchschnittsverbrauch. Beide Vergleichswerte bleiben aus der Berechnung heraus. Ein aktueller Reichweitenwert aus dem Kombiinstrument hat Vorrang.

Nach dem Einschalten der Zündung holt die App fehlende Teile der OBD-Sensorliste nach. Sobald das Fahrzeug wieder Messwerte liefert, läuft die Erkennung zwischen den normalen Abfragen weiter. Bei wiederholten Fehlschlägen steigt die Wartezeit von zwei auf höchstens 16 Sekunden.

Unter **Taxometer → Verbrauch vergleichen** stehen die aktuellen Messungen und Schätzungen getrennt von den abgeschlossenen Fahrten. Ab 5 km/h laut OBD zeigt die App auch l/100 km. Ein Strich steht für einen fehlenden Wert.

Unter **Einstellungen → OBD und Sensoren → OBD teilen und Zweitdisplay** stehen sechs Plätze für gekoppelte Geräte bereit. Das Kartenbild lässt sich je Platz gesondert aktivieren. Hinten genügt auf dem Willkommensbildschirm **Als Zweitdisplay öffnen**. [Anleitung und Bluetooth-API für andere Apps](docs/BLUETOOTH-API.md)

Beim Golf VII Diesel mit aktivierter VW-Option versucht die App auch 01 2F direkt am Motorsteuergerät und [22 2294 für die Restreichweite](https://pelican.clutch.engineering/cars/volkswagen/golf/parameters) am Kombiinstrument. Die Unterstützung variiert je nach Baujahr. Vor dem Tanken im Stand **Prüfwert vor dem Tanken merken** wählen und hinterher bei einem frischen Wert die Differenz mit dem Beleg vergleichen. Bei ausbleibender erster Öltemperatur aus dem Kombiinstrument wiederholt die App die Abfrage kurz hintereinander, sofern das Steuergerät die Kennung nicht ausdrücklich abgelehnt hat.

## Android CAR 1.0.3 · Build 25

Bei älteren Golf-Aufzeichnungen prüft die App, ob die Werte der ersten Lambdasonde zur früheren Umrechnung passen. Nur wenn eine spätere Fahrt desselben Fahrzeugs auch den wiederkehrenden Grenzwert im Messbereich bis 32 bestätigt, rechnet sie diese Werte für die Auswertung nach. Die Originaldaten bleiben bestehen. Die CSV enthält in diesem Fall eine zusätzliche Spalte mit den nachgerechneten Werten.

Für den Golf VII mit Dieselprofil vergleicht **Taxometer → Verbrauch vergleichen** auch die Einspritzmenge mit Luftmasse und Lambda. Die App fragt zunächst die [Standardmessgröße A2](https://obd2pid.com/pids) ab. Wenn sie fehlt und die VW-Fahrzeugdaten aktiviert sind, versucht sie den [VW-Messwert 1139](https://github.com/OBDb/Volkswagen-Golf/blob/main/signalsets/v3/default.json). Ob er verfügbar ist, hängt vom Motorsteuergerät ab. Die Schätzung setzt vier Zylinder und einen Viertaktmotor voraus. Sie nutzt nur zeitlich zusammenpassende Messungen. Unter **Welche Strecken zählen?** steht, welche Fahrten und Teilstrecken im Durchschnitt fehlen. Den manuellen Ersatzverbrauch bearbeitest du nur unter **Taxometer → Kosten bearbeiten**.

Die violette Linie zeigt im Cockpit, Vollbild und Navi den gefahrenen Weg der laufenden Fahrt. GPS-Lücken unterbrechen die Linie. Die letzten 3.000 Punkte bleiben für die Live-Karte verfügbar. Die komplette aufgezeichnete Strecke bleibt im Fahrtenbuch.

Unter **Taxometer → Verbrauch vergleichen** stehen der direkte Durchfluss, die Schätzung aus Kraftstoffmasse und die Schätzung aus Luftmasse und Lambda. Differenzen beziehen sich auf zeitgleich erfasste Strecken. Der OBD-Schnitt berücksichtigt alle abgeschlossenen Fahrten des Fahrzeugs mit mindestens 250 m Messstrecke und mindestens 80 % Abdeckung nach Fahrzeit und Strecke. Ohne eigenen Fahrtwert gelten der OBD-Schnitt, danach der Verbrauch zwischen Volltankungen und zuletzt die manuelle Angabe. Unter **Fahrten → Fahrt ansehen → OBD-Auswertung und CSV** findest du die gespeicherten Sensorwerte. Die verschlüsselte Sicherung enthält diese Messpunkte.

Das Taxometer zeigt den OBD-Verbrauch, die erfasste Strecke und die Quelle der Schätzung. Die Fahrtenliste enthält Kosten pro Fahrt und Monat. Das Tankbuch trennt die Preise nach Sorte.

Für die automatische NAS-Sicherung gibst du den vorhandenen Ordner als `IP/Freigabe/Ordner` ein. Mit dem Augensymbol in jedem der drei Felder kannst du deine Eingabe prüfen. Verwende für die Sicherung ein anderes Passwort als für den NAS-Zugang. Ab vier Zeichen kannst du sichern.

Bei einem kurzen Sicherungspasswort erzeugt die App einmalig einen zusätzlichen Schlüssel. Bewahre ihn getrennt vom Handy auf. Nach einer Neuinstallation oder einem Gerätewechsel brauchst du ihn zusammen mit dem kurzen Passwort. Auf dem bisherigen Gerät lässt er sich in der NAS-Sicherung erneut anzeigen. Für ältere Sicherungen gilt weiterhin das damalige Passwort.

## Warum finde ich auch 0.7.0 und 0.9.x?

- **MorliDrive 0.7.0** und die **0.9.x-Testreihe** gehören zum [Vorgängerprojekt](https://github.com/Funkenflug-Innovation-Laboratories/MorliDrive). Die Markierung „Latest“ auf GitHub gilt jeweils für das einzelne Repository.
- **Spurfalke ab 1.0.0** hat eigene App-Kennungen. Wer neu einsteigt, kann die APK oben direkt installieren.
- Wer **CAR 1.0.16** verwendet, kann 1.0.17 als Update installieren. Einstellungen und importierte Aufnahmen bleiben dabei erhalten.

**Frühere Versionen** · [CAR 1.0.16](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/tag/v1.0.16) · [CAR 1.0.10](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/tag/v1.0.10) · [CAR 1.0.9](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/tag/v1.0.9) · [CAR 1.0.8](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/tag/v1.0.8) · [CAR 1.0.7](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/tag/v1.0.7) · [CAR 1.0.3](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/tag/v1.0.3) · [1.0.0 Build 2 mit APKs](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/tag/v1.0.0%2B2) · [1.0.0 Build 1 als Quellstand](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/tag/v1.0.0) · [MorliDrive und Spurfalke Lab bis 0.9.30](https://github.com/Funkenflug-Innovation-Laboratories/MorliDrive)

## Wechsel von der Android-Testversion

Ab 1.0.0 gelten neue Paketkennungen und eine neue Android-Release-Signatur. Die alte Testversion kann parallel installiert bleiben. Nur eine App für die Aufzeichnung verwenden.

1. [Spurfalke CAR Test 0.9.30](https://github.com/Funkenflug-Innovation-Laboratories/MorliDrive/releases/tag/v0.9.30) und Spurfalke CAR 1.x auf demselben Gerät installieren. Die neue App muss noch im Einrichtungsbildschirm sein. Android 9 oder neuer ist erforderlich.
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

- **0°** neben der GPS-Taste richtet die Offline-Karte im Cockpit, im Vollbild und im Navi in Fahrtrichtung aus. Bei ausgeblendeten Tasten einmal auf die Karte tippen. Das Handy fest in der Halterung lassen. Die Karte folgt zunächst GPS. Mit Rotationssensor lernt die App die neue Richtung nach mindestens vier Sekunden gerader Fahrt ab 15 km/h bei gutem Empfang. Bei aktiver Bediensperre die Kalibrierung im Stand starten. Die GPS-Taste allein behält die Ausrichtung bei, langes Drücken wechselt zwischen Norden und Fahrtrichtung.
- Beim Zoomen in der GPS-Nachführung behalten Doppeltipp, Zwei-Finger-Geste und Zoomtasten den Kartenmittelpunkt bei. Nach einer Berührung holt die Karte die letzte plausible Position nach. Nach manuellem Verschieben bleibt die freie Ansicht bis zur Rückkehr zur GPS-Nachführung erhalten.
- Die Offline-Vektorkarte berechnet einen größeren Rand und lädt vor automatischen Zoomwechseln die nächste Stufe von der Mitte aus. Bei aktiver Route beginnt das Heranzoomen bei 130 km/h etwa einen Kilometer vor der Abzweigung. Ein manueller Zoom setzt die Automatik 30 Sekunden aus. Für lokale MBTiles hält die App bei genügend Speicher eine zusätzliche Kachelreihe bereit.
- **Einstellungen → Cockpit und Bedienung → Bedienung nur im Stand** ist ab Werk aus. Mit dem Schalter begrenzt eine erkannte Bewegung die Bedienung. Frisches OBD-Tempo hat Vorrang vor GPS. Eine laufende Aufzeichnung allein sperrt die Menüs auch bei aktivierter Option nicht. Beim Fahrzeugwechsel wird die alte Fahrt geschlossen. Eingaben unterwegs einer mitfahrenden Person überlassen.
- Das Tempolimit steht in der Kartenansicht, im Cockpit und in den Live-Sensoren. Ohne aktive Route nutzt die App einen österreichischen Offline-Index der ausdrücklich eingetragenen Geschwindigkeiten. Ein Strich bedeutet, dass die Zuordnung fehlt oder unsicher ist. Das Schild zeigt eine Kartenangabe. Beschilderung, zeitabhängige Limits, Fahrzeugklasse und aktuelle Sperren vor Ort beachten.
- Die Hauptroute lässt sich starten, während die App die kürzere Alternative berechnet. Blau mit dunkelblauem Rand kennzeichnet die Hauptroute, Violett die Alternative. Die gefahrene Strecke verschwindet. Die GPS-Spur ohne Zielführung kann unter **Navigation und Sprachansagen** separat eingeschaltet werden.
- Nach zwei abweichenden GPS-Messungen versucht Spurfalke eine neue Route. Die Schwelle berücksichtigt die GPS-Genauigkeit. Für dasselbe Ziel ohne offene Stopps kann BRouter den Rest der Strecke wiederverwenden. Ziel, Meidepunkte und Profil müssen dazu passen. Der Fahrdienst betreut die aktive Route auch auf anderen Seiten.
- Für die B70 bei **Am Vorum in Voitsberg** prüft die App lokal, ob die kurze Rampe in die östliche Fahrtrichtung führt. In diesem Fall berechnet sie die Route mit gesperrtem Rampenzugang erneut. Der Test für den westlichen Anfahrtsweg verlangt die zweite Ausfahrt am Kreisverkehr und die Brücke. Die Korrektur betrifft diese Anschlussstelle. Weitere fehlerhafte oder fehlende Abbiegeverbote in den Kartendaten bleiben möglich.
- Bei GPS-Ausfall erscheint nach drei Sekunden eine als geschätzt gekennzeichnete Position entlang der Route. Frisches OBD-Tempo einschließlich 0 hat Vorrang. Andernfalls gilt das letzte Tempo, begrenzt durch ein bekanntes Kartenlimit. Außerhalb kartierter Tunnel endet die Schätzung spätestens nach 90 Sekunden mit OBD oder 45 Sekunden ohne OBD. Bei einem erkannten Tunnel reicht das Zeitfenster bis zum Ausgang, maximal 15 Minuten mit OBD oder 10 Minuten ohne OBD. Die Anzeige hält vor dem nächsten Manöver, Zwischenziel oder Ziel. Erst nach GPS-Rückkehr werden Abbiegungen bestätigt. Das Fahrtenbuch und die Synchronisierung erhalten nur echte GPS-Punkte.
- Unter **Einstellungen → Karte und Navigation → Navigation und Sprachansagen → Testansage abspielen** lässt sich die deutsche Offline-Stimme prüfen. Bei fehlender Stimme in den Android-Einstellungen ein deutsches Sprachpaket installieren. Abbiegungen und Ausfahrten bleiben bei ausgeblendeten Bedienelementen sichtbar. Bei schnellen Fahrten oder zugeordneten Ausfahrten gibt es eine Vorankündigung bis zu 1,5 km vorher.
- Mit aktiver Zielführung startet die Aufzeichnung beim nächsten gültigen GPS-Punkt und übersteht längeren Stillstand. Ankunft oder Abbruch geben die automatische Fahrterkennung wieder frei. Das manuelle Stoppen des GPS-Dienstes beendet die Aufzeichnung.
- Ohne aktive Zielführung prüft der Fahrdienst alle fünf Sekunden, ob seit mindestens fünf Minuten keine Bewegung mehr gemeldet wurde. Das beendet die Fahrt auch bei gleichzeitigem Verlust von GPS und OBD. Bei einem langen Empfangsausfall während der Fahrt kann dadurch eine neue Teilstrecke entstehen.

## Editionen für Android

| App | Build-Parameter | Paketkennung | Umfang |
| --- | --- | --- | --- |
| Spurfalke CAR | `-Pedition=CAR` | `at.mlautner.spurfalke.car` | GPS, Fahrzeugprofile und OBD |
| Spurfalke Motorcycle | `-Pedition=Motorcycle` | `at.mlautner.spurfalke.motorcycle` | GPS, Tankbuch, keine OBD-Menüs und keine Bluetooth-Berechtigung |
| Spurfalke LKW | `-Pedition=LKW` | `at.mlautner.spurfalke.lkw` | Testversion mit GPS und Standard-OBD |

Alle Varianten nutzen derzeit das Pkw-Straßenprofil. **LKW prüft keine Lkw-Verbote, Höhen, Breiten, Achslasten, Gewichtsgrenzen oder fahrzeugspezifischen Tempolimits.** Für Motorcycle gibt es ebenfalls noch kein eigenes Routingprofil. Jede Installation hat eigene Daten und Offline-Karten. Nur eine Variante gleichzeitig mit dem OBD-Adapter verbinden.

Die österreichischen Zusatzdaten stammen aus [OpenStreetMap](https://www.openstreetmap.org/copyright) über [Geofabrik](https://download.geofabrik.de/europe/austria.html) unter ODbL. Mit Installationen von Python und osmium erzeugt `python tools/limits.py austria.osm.pbf app/src/main/assets/austria.limits` den separaten Tempoindex. Stand des enthaltenen Index ist der 22. Dezember 2026. Nur benachbarte Kacheln werden im Hintergrund entpackt.

## Taxometer

Über **Fahren → Taxometer** neben **Fahrzeug** öffnest du den Preis pro Kilometer, pro 100 km und für die laufende Fahrt. Im Stand nach Fahrtende erscheint die letzte gespeicherte Strecke mit dem aktuellen Kostensatz. Die Schnellaktion lässt sich unter **Cockpit und Bedienung** verschieben oder ausblenden.

Unter **Einstellungen → Fahrzeug und Tank → Taxometer · Kilometerkosten** hinterlegst du deine Werte pro Fahrzeug. In **Fahrten** siehst du die Kosten pro Fahrt und für den ganzen Monat. Die Schätzung verwendet den aktuellen Literpreis und die aktuellen Fahrzeugkosten auch für ältere Strecken. Fehlende Posten kennzeichnet die App mit „Teilbetrag“. Die Monatskosten und die in diesem Monat bezahlten Tankrechnungen sind getrennt ausgewiesen.

- **Kraftstoff** verwendet den nach Litern gewichteten Preis der gewählten Sorte. Der durchschnittliche Verbrauch stammt vorzugsweise aus Volltankungen mit Kilometerstand. Bis dahin kombiniert das Taxometer die erfassten OBD-Strecken mit der Verbrauchsangabe aus dem Tankdialog für die übrigen Kilometer. Für fehlende Werte gibt es im Taxometer einen Ersatzverbrauch und einen Ersatzpreis.
- **Ölwechsel und sonstiger Service** teilen den jeweiligen Preis durch das Intervall in Kilometern. Ein im Service enthaltener Ölwechsel sollte nur einmal berücksichtigt werden.
- **Weitere Wartung** verteilt einmalige Ausgaben seit dem Kauf auf die seitdem gefahrenen Kilometer. Garage-Einträge werden nicht zusätzlich eingerechnet.
- **Fixkosten** verteilen den Jahresbetrag auf die Jahreskilometer. 900 € Versicherung bei 15.000 km ergeben 6 Cent pro Kilometer. Wenn das Kilometerfeld leer ist, schätzt die App die Fahrleistung ab 30 Tagen anhand der beendeten Fahrten des Fahrzeugs. Sie betrachtet höchstens die letzten 365 Tage. Bei unvollständiger Aufzeichnung empfiehlt sich eine eigene Angabe. Diese hat Vorrang.
- **Wertverlust** verteilt die Differenz zwischen Kaufpreis und heutigem Fahrzeugwert auf die Kilometer seit Kauf. Ein Wertzuwachs wird mit 0 € Wertverlust angesetzt. Dafür braucht die App den Kilometerstand beim Kauf und einen kalibrierten aktuellen Stand. Die laufenden Kosten stehen auch separat in der Aufteilung.

## OBD-Verbrauch im Taxometer

Für die letzten 100 abgeschlossenen Fahrten mit Strecke wertet die App die gespeicherten GPS-Punkte und die zugehörigen OBD-Daten des Fahrzeugs aus. Pro Messpunkt verwendet sie bevorzugt den Kraftstoffdurchfluss in l/h. Fehlt er, kann sie aus dem Kraftstoffmassenstrom oder aus Luftmasse und gemessenem Breitband-Lambda desselben GPS-Punkts einen Schätzwert berechnen. Dafür braucht sie die Kraftstoffart aus OBD oder der Sortenauswahl. In den historischen Daten fehlen die genauen Zeitabstände zwischen einzelnen Sensorabfragen. Schätzungen können vom Bordcomputer abweichen.

Die Auswertung summiert Liter über benachbarte Messpunkte einschließlich Leerlauf. Sie überspringt Messlücken über fünf Sekunden sowie Abschnitte mit fehlenden Durchflusswerten. Fahrten mit mindestens 250 m erfasster Strecke und mindestens 80 Prozent Abdeckung nach Strecke und Bewegungszeit erhalten einen eigenen Verbrauch. Der Monatsbetrag summiert die Schätzungen der einzelnen Fahrten. Ab insgesamt 5 km geeigneter Strecken steht ein nach Strecke gewichteter OBD-Schnitt bereit. Für fehlende Strecken gilt der Tankbuchschnitt oder die eigene Angabe. Wenn beides fehlt, kann der OBD-Schnitt auch diese Strecken schätzen.

## Spritpreise aus Paperless

Unter **Tanken → Paperless sortieren → Fahrzeugsorte** wählst du Super 95, Super Plus 98, Super 100, Diesel oder Diesel Plus. Für gemischte Tankungen kannst du alle Diesel- oder alle Benzinsorten zusammenfassen. Heizöl hat eine separate Preisübersicht und zählt weder für die Fahrten noch für den Tankstand. Bei der manuellen Eingabe kannst du alle sechs Sorten auswählen.

**Alte und neue Belege laden** durchsucht den Tankbelegfilter und sucht zusätzlich nach Kraftstoff- und Tankstellenbegriffen. Der Fahrzeug-Tag ist für die Preisauswertung optional. Belege anderer zugeordneter Fahrzeuge werden aussortiert. Die App liest Paperless und speichert die Preisdaten lokal. Der erkannte Originaltext wird für die Auswertung vorübergehend geladen.

Die Preisübersicht zeigt den nach Litern gewichteten Durchschnitt über alle passenden Einträge und getrennt für 30 und 365 Tage. Ein Beleg zählt nur einmal. Unter **Prüfen** kannst du fehlende Angaben ergänzen und bei einem bereits gebuchten Bon die Sorte zuordnen. Eine Zuordnung ändert weder Tankstand noch Ausgaben. Für eine tatsächliche Buchung öffnest du den Beleg, prüfst die Tankdaten und speicherst ihn.

**Bonfotos prüfen** zeigt bei unvollständig erkannten Belegen die erste Seite aus Paperless an. Antippen vergrößert die Vorschau. Wähle die Sorte und übernimm Liter und Kraftstoffbetrag vom Bon. Kontrolliere den errechneten Literpreis vor dem Speichern. Bei unleserlichen Angaben hilft **Überspringen**. Die Vorschau wird aus dem privaten App-Cache nach dem Laden wieder entfernt.

Nach dem ersten Abruf aktualisiert **Tanken** eine mehr als sechs Stunden alte Preisübersicht beim Öffnen. Auch der optionale automatische Paperless-Abgleich erneuert die Preise. Ohne Verbindung bleibt die letzte vollständige Auswertung erhalten. Über **Nur gebuchte Tankvorgänge** lässt sich die zusätzliche Auswertung abschalten.

## Tanken und Live-Sensoren

- In **Meine Anzeigen** und **Live-Sensoren** eine Kachel gedrückt halten, an die gewünschte Stelle ziehen und loslassen. Am oberen und unteren Rand der Liste scrollt die Ansicht mit. Eine außerhalb der Liste losgelassene Kachel kehrt zurück. Die App merkt sich die Reihenfolge pro Fahrzeug und Ansicht. **Anpassen** öffnet weiterhin die Einstellungen für Spalten, Breite, Tacho und die Auswahl der eigenen Kacheln. Ein kurzer Tipp auf den Tank öffnet die Tankangaben.

- **DPF und NOₓ-Speicherkat** erscheinen bei gemeldeter Regeneration als Hinweis im Cockpit. Oben in den Live-Sensoren stehen der aktuelle Status und die beobachtete Dauer. Bei bereits laufender Regeneration kennzeichnet ≥ die Mindestdauer. Wenn das Steuergerät nach einer laufenden Regeneration ausdrücklich „inaktiv“ meldet, erscheint für 20 Sekunden der Hinweis zum Ende. Bei eingeschalteter Sensoraufzeichnung merkt sich die App pro Fahrzeug das letzte bestätigte Ende und die beobachtete Dauer. Eine Lücke von mehr als acht Sekunden unterbricht die Messung. Die App leitet die Regeneration ausschließlich aus den [Statusbits von 01 8B](https://pelican.clutch.engineering/cars/volkswagen/golf/parameters) ab. Fehlt das Signal, kann auch eine hohe Abgastemperatur die Regeneration nicht bestätigen. Für das Cockpit muss die Abfrage weiterer OBD-Werte im Hintergrund aktiv sein.
- **Tanken** öffnet das Tankbuch direkt. Eine laufende Aufzeichnung, GPS-Drift oder fehlender Empfang verhindern den Eintrag nicht. Während der Fahrt die Eingabe einer mitfahrenden Person überlassen. Die Fahrterkennung läuft weiter.
- Die Tankanzeige im Cockpit oder die Tankkachel unter **Fahrzeug → Live-Sensoren** öffnet den Füllstand. Ein aktueller OBD-Prozentwert hat Vorrang. Ein eigener Prozentwert ohne Verbrauch oder Tankgröße erscheint als manueller Startwert. Bei **Ø fehlt** den Durchschnittsverbrauch in l/100 km eintragen und die Felder für Füllstand und Tageszähler leer lassen. So bleibt der bisherige Start erhalten. Mit Tankgröße und Durchschnittsverbrauch oder einem passenden Tankbuchschnitt berechnet die App den Resttank (≈).
- Eine Volltankung ohne Kilometerstand kann zwischen zwei Fahrten als Startwert dienen. Wenn der Eintrag erst später erfolgt, unter **Tanken → Tankstand → Tageszähler seit Volltanken** die bereits gefahrenen Kilometer eintragen. Dazu sind Tankgröße und Durchschnittsverbrauch für die Restberechnung nötig. Die App rechnet nur ab dem letzten Startwert. Nachträglich eingetragene Teilbetankungen vor diesem Startwert sind im Tageszähler nicht berücksichtigt. Das Fahrtenbuch und der kalibrierte Gesamtzähler bleiben unverändert.
- **Fahrzeug → Live-Sensoren** zeigt zuerst Tank, Motoröltemperatur, Verbrauch in l/h und l/min. Die drei Standardabfragen 01 2F, 01 5C und 01 5E laufen auch bei unvollständiger Sensorliste. Bei fehlenden Tank- und Ölwerten wiederholt die App die Abfrage zweimal nach je mindestens 2,5 Sekunden, danach alle 30 Sekunden. Ein Messwert bleibt maximal 15 Sekunden gültig. Motoröltemperatur ist auch als eigenes Cockpit-Feld wählbar.
- Die Option **VW-Fahrzeugdaten für Tank und Öl lesen** im Tankdialog ist pro Profil abschaltbar und standardmäßig aus. Fehlen Standardwerte, fragt CAR bei passendem Adapter das Kombiinstrument und für den Tank auch das Motorsteuergerät ab. Für Prozentwerte die richtige Tankgröße eintragen. Zusätzliche Angaben sind in den Live-Sensoren mit „VW“ gekennzeichnet. Bei der ersten Nutzung mit der Fahrzeuganzeige vergleichen.
- Die Kacheln der Breitbandsonden zeigen den gemessenen λ-Wert mit drei Nachkommastellen. Bei reinen Spannungssignalen bleibt die Einheit V.
- **Turbo · Ladedruck** zeigt den [relativen Saugrohrdruck](https://www.pullscan.com/learn/articles/how-to-monitor-turbo-boost-using-obd-ii) in bar. Dazu zieht die App vom absoluten Saugrohrdruck (01 0B) den gemessenen Umgebungsluftdruck (01 33) ab und teilt die Differenz in kPa durch 100. Unterdruck erscheint mit Minuszeichen. Bei fehlenden oder veralteten Werten bleibt die Anzeige leer. Wählbar in **Cockpit gestalten** und unter **Meine Anzeigen → Anpassen**.
- Wenn der Motor keine l/h liefert, kann die App für Benzin oder Diesel den Kraftstoffmassenstrom oder zeitlich passende Messwerte für Luftmasse und Breitband-Lambda nutzen. Solche Werte tragen ein ≈. Meldet das Fahrzeug keine Kraftstoffart und zeigen die Monitorantworten übereinstimmend Selbstzündung, erscheint bei der Schätzung „Diesel angenommen“. Der Kraftstoffcode bleibt leer. Die App rechnet l/h durch 60 in l/min um. Ohne geeignete Quelle bleibt die Anzeige leer.
- Die Messbereiche für Lambda, Saugrohrdruck und Luftmasse richten sich nach den gemeldeten Konfigurationswerten 01 4F und 01 50 ([ISO 15031-5, Tabellen B.60 und B.61](https://studylib.net/doc/27478766/iso-15031-5%255b1%255d)). Bei fehlender oder widersprüchlicher Antwort auf eine angekündigte Konfiguration wartet die App auf gültige Angaben. Bereits gespeicherte Messwerte bleiben unverändert.
- **Fahrten → Fahrt ansehen → OBD-Auswertung und CSV** zeigt für die laufende Fahrt einen Zwischenstand beim Öffnen. Die Übersicht zählt GPS-Punkte mit mindestens einem OBD-Wert für die gesamte Fahrt und separat ab 3 km/h laut GPS. Dazu kommt die Anzahl pro Sensor. Liegt bei der Verarbeitung eines GPS-Punkts bereits ein neuerer Messwert vor, kann die App die unmittelbar vorherige Antwort verwenden. Die Messung muss vor oder genau am GPS-Zeitpunkt liegen und darf höchstens fünf Sekunden alt sein. Der CSV-Export ist nach Fahrtende verfügbar.
- Zusätzlich zu den 88 Standardwerten im Katalog zeigt die Live-Ansicht unter den Kacheln je nach Fahrzeug weitere Angaben. Dazu gehören die Regeneration des Partikelfilters, einzelne Temperaturen von Abgas, Ladeluftkühler und Kühlmittel sowie Angaben zu den Lambdasonden und OBD-Prüfungen. Die [Aufteilung der Sensorfelder](https://pelican.clutch.engineering/cars/volkswagen/golf/parameters) berücksichtigt die vom Fahrzeug gemeldeten Sensoren. Die ursprünglichen Hexdaten stehen darunter.
- Die VW-Option verwendet am Kombiinstrument (714 → 77E) die [Leseabfragen für Tank und Öl](https://vwts.ru/forum/topic/245945/) 22 2206 in Litern und 22 202F mit einem Offset von −58 °C. Meldet das Kombiinstrument 2206 als nicht verfügbar (7F 22 31), prüft die App zusätzlich [22 229A in Achtellitern](https://pelican.clutch.engineering/cars/volkswagen/jetta/parameters). Die Unterstützung variiert je nach Fahrzeug. Die App setzt die [ELM327-Adressierung](https://www.elmelectronics.com/wp-content/uploads/2016/07/ELM327DS.pdf) danach zurück. VW-Werte fließen nur in die Anzeige und den Live-Verlauf ein. Die Rohdaten und die Messwertspalten im Fahrtenbuch bleiben den Standardabfragen vorbehalten.
- Nach der Antwort 7F 22 31 prüft die App jeweils den nächsten Tankwert. Es folgen die [Motorsteuergerät-Abfragen](https://pelican.clutch.engineering/cars/volkswagen/jetta/parameters) 22 F42F, 22 14B4 und 22 24FC (7E0 → 7E8) sowie [22 100C am Motor und 22 22B0 am Kombiinstrument](https://pelican.clutch.engineering/cars/seat/arona/parameters). Liefert 100C zweimal eine passende positive Antwort mit nur einem Datenbyte und gab es auf dieser Verbindung noch keinen VW-Tankwert, prüft die App zusätzlich 22B0. Sie rechnet das einzelne Byte nicht in Liter oder Prozent um. Die Kennungen sind für einzelne Modelle dokumentiert. Die Verfügbarkeit und Bedeutung können je nach Steuergerät abweichen.
- Die Kurven für die letzten 60 Sekunden laufen im Fahrdienst auch bei geschlossener Sensoransicht und im Stand. Unter **OBD und Sensoren → Sensoraufzeichnung und Warnungen** lassen sich die zusätzlichen Abfragen und die Speicherung zu GPS-Punkten getrennt steuern. Die dauerhafte Fahrtenbuchaufzeichnung bleibt an aufgezeichnete Fahrten mit gültigen GPS-Punkten gebunden. Die Messwertspalten enthalten empfangene Werte, keine geschätzten Verbräuche oder manuellen Prozentwerte.
- Beide Kartendarstellungen folgen der Spur aus dem Fahrdienst. Sie berücksichtigen beim Wiederöffnen die zuletzt aufgezeichneten Punkte der aktuellen Fahrt (bis zu 3.000). Bei GPS-Lücken über fünf Sekunden oder unplausiblen Sprüngen beginnt ein neuer Linienabschnitt.
