# Spurfalke CAR für iPhone

**Version 1.0.3 · Build 26 · iOS 17 oder neuer**

[Bedienungsanleitung](CAR.md) · [Builds und Prüfergebnisse](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/actions/workflows/ios.yml?query=branch%3Arelease%2Fios)

Dieser Branch enthält das Xcode-Projekt für CAR. Als Vorlage dient [Spurfalke CAR 1.0.3 für Android](https://github.com/Funkenflug-Innovation-Laboratories/Spurfalke/releases/tag/v1.0.3). Die iPhone-Version hat eine eigene Buildnummer und den Bundle-Identifier `at.mlautner.spurfalke.ios`.

## Erste Fahrt

1. Im Stand unter **Einstellungen → Fahrzeug und Tank** das Auto auswählen und den Kilometerstand eintragen.
2. Unter **Fahren** das Fahrtenbuch einschalten, wenn die Fahrt aufgezeichnet werden soll. GPS starten und auf eine gültige Position warten. Ein BLE-Adapter für OBD ist optional.
3. Unter **Tanken → Fahrten** die gespeicherte Strecke ansehen, bei Bedarf teilen oder zusammenführen und die Fahrtkosten prüfen.

Die App bietet eine Straßenübersicht für Österreich, GPX-Touren, Abbiegehinweise, Fahrzeugprofile, Wartungstermine, Tankbuch, Preisarchiv und CSV-Export. Paperless-ngx und Dawarich sind optional. Jeder Versand einer Fahrt an Dawarich erfordert eine Bestätigung.

## Auf dem Mac bauen

Den vollständigen Branch auschecken. Xcode benötigt zusätzlich zum Ordner `ios` den Fahrzeugkatalog und die drei Kartendateien aus dem Repository. Die [Datenquellen und Lizenzen](CAR.md#karte-navigation-und-daten) stehen in der Anleitung.

1. `ios/Spurfalke.xcodeproj` öffnen und das Schema **Spurfalke** wählen.
2. Für den Simulator ein iPhone mit iOS 17 oder neuer auswählen und **Run** starten.
3. Für ein echtes iPhone unter **Signing & Capabilities** ein berechtigtes Apple-Entwicklerteam auswählen. Das unsignierte Prüfprodukt lässt sich nicht direkt installieren.

Für die vollständige Prüfung im Hauptverzeichnis des Repositorys ausführen.

```sh
bash ios/check-car.sh
```

Der Lauf führt die Swift-Pakettests aus, baut die arm64-App in der Konfiguration Release und vergleicht Versionsnummer, Kennung, Berechtigungsangaben und gebündelte Daten mit den erwarteten Werten. Danach laufen fünf Bedienungstests mit simulierten Fahrten auf einem vorübergehend angelegten iPhone. `bash ios/check-car.sh --device-only` lässt die Bedienungstests aus. `bash ios/check-ui.sh CAR` startet sie separat.

In GitHub Actions laufen die vier Tests zu Fahrten, Karten und großer Schrift auf einem eigenen Simulator. Der Tankbuchtest beginnt auf einem zweiten iPhone mit einem leeren Fahrzeugprofil. Beide Läufe müssen die erwartete Anzahl an Tests ohne Fehler und ohne übersprungene Tests abschließen.

## Unterschiede zur Android-Version

- Die Offline-Karte und die Adresssuche verwenden lokale Österreich-Daten. Für die Berechnung einer Straßenroute benötigt Apple Karten eine Verbindung. BRouter und der Import vollständiger Offline-Karten fehlen.
- OBD setzt einen geeigneten BLE-Adapter voraus. VW-spezifische Zusatzabfragen sind noch unvollständig.
- Der Abgleich mit Paperless und der Versand an Dawarich erfolgen manuell. Der verschlüsselte Android-Backup-Import und die NAS-Sicherung sind noch offen.
- Reale Fahrten mit gesperrtem Bildschirm, Sensoren, BLE-Hardware und eigenen Servern benötigen gesonderte Praxistests.
