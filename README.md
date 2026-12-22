# Sokoban für GeoWorks 1 – Version 1.0

*English edition: **Sokoban EN** (`SOKOBAEN.GEO`), see [readme.txt](readme.txt).*

Kistenschieben mit animierter Grafik als native 8086-Anwendung für das
Ensemble-1.2-Profil des [PC/GEOS 1 SDK](https://github.com/dnesbitt142/pcgeos-1-sdk-v2)
(GeoWorks 1.28). Das Spielprinzip ist das bekannte Sokoban; Code, Grafik und
Level sind eigene.

![Level 33 in GeoWorks 1.28](docs/sokoban.gif)

## Spielregeln

Die Lagerarbeiterin schiebt jede Kiste auf eine der leuchtenden Lampen. Sie
kann nur schieben, nicht ziehen, und nur eine Kiste auf einmal. Rechts stehen
Schritte, Schübe, die kleinste mögliche Zahl von Schüben (*Optimal*) und der
eigene *Rekord*.

Sterne: drei für die kleinste Zahl von Schüben, zwei für höchstens ein
Viertel und zwei Schübe mehr, sonst einen.

## Bedienung

| Eingabe | Wirkung |
|---|---|
| Pfeiltasten | gehen und schieben (gedrückt halten: weitergehen) |
| Klick auf ein freies Feld | auf dem kürzesten Weg dorthin gehen |
| Klick auf eine Kiste direkt daneben | diese Kiste schieben |
| **U** oder Rückschritt | Zug zurück, beliebig oft |
| **R** | Level neu starten |
| **N** / **P** | nächstes (wenn frei) / voriges Level |
| Klick, Leertaste, Eingabe nach Erfolg | nächstes Level |

Menüs: **Spiel** (Neu starten, Zug zurück, Lösung zeigen, Info über Sokoban,
Verlassen F3), **Level** (Erstes, Voriges, Nächstes, Höchstes), **Hilfe**.

## Grafik

- Bilder in 24, 32 und 48 Pixeln, dazu 64 und 96 Pixel in doppelter Größe.
  Das Spiel nimmt die größten, die ins Fenster passen; es lässt sich auch
  bildschirmfüllend spielen.
- Gehen, Schieben, Blinzeln, leuchtende Lampen, Funkeln, Jubeln, Sterne.
- Bewegtes wird erst im Speicher zusammengesetzt und dann mit einem
  `GrDrawBitmap` gezeichnet, deshalb flackert nichts.
- Alle 15 Level ein anderes Aussehen (Ziegel, Eis, Garten, Nacht).

![Level 55](docs/level55.png)

## Level und Spielstand

60 Level mit einer bis sechs Kisten. `tools/levelgen.c` baut zufällige Räume
und sucht vom Ziel aus rückwärts alle Stellungen ab; so ist jedes Level lösbar
und die kleinste Zahl von Schüben bekannt. `tools/gen_levels.py` wählt aus rund
100 000 Kandidaten aus und spielt jede Lösung zur Kontrolle nach.

Am Anfang sind drei Level frei, ein geschafftes Level *n* gibt alle bis *n*+3
frei. Spielstand und Rekorde: `GEOWORKS\STATE\SOKOBAN.SAV` (englisch
`SOKOBAEN.SAV`).

## Installation

GeoWorks beenden, `SOKOBAN.GEO` (bzw. `SOKOBAEN.GEO`) nach `GEOWORKS\WORLD`
kopieren, GeoWorks starten und im GeoManager doppelklicken.

![Start aus dem GeoManager](docs/geomanager.png)

## Bauen und testen

```sh
SDK=/pfad/zu/pcgeos-1-sdk-v2 sh build.sh        # out/SOKOBAN.GEO, out/en/SOKOBAEN.GEO
SDK=/pfad/zu/pcgeos-1-sdk-v2 sh tests/test.sh   # Emulator-Test (unicorn, pillow)
```

Bilder und Level neu erzeugen (Python 3 mit numpy und pillow, gcc):

```sh
python3 tools/make_sprites.py && python3 tools/make_icon.py
gcc -O3 -o out/levelgen tools/levelgen.c && python3 tools/gen_levels.py
```

Der Test spielt alle 60 Level in einem 8086-Emulator durch und vergleicht
jeden Schritt mit den Regeln; dazu Zug zurück, gehaltene Tasten, Maus,
Freischalten, Lösung zeigen, Spielstand, Fenstergrößen und Speicherzugriffe.

## Stand

Version 1.0 (Build `20261222-SKBN1`), geprüft in GeoWorks 1.28 unter DOSBox
0.74 mit VGA 640x480 und SVGA 800x600 (16 Farben): Start aus dem GeoManager,
Tasten, Maus, Menüs, Hilfe, Info, Maximieren, Minimieren, Beenden. Mit den
64K-Treibern `BB72_64.GEO` usw. noch nicht geprüft.

Hinweis für andere Programme: Die Animation schickt sich über die
Nachrichtenschlange selbst eine Nachricht. Sie muss anhalten, sobald das
Fenster geschlossen wird oder zum Symbol wird (0x0057 am Vis-Objekt, dazu
0x0005 und 0x0A03 am Prozess), sonst meldet GEOS „bad handle passed to system“.

## Lizenz

Apache-Lizenz 2.0, Copyright 2026 Johannes Möller.
