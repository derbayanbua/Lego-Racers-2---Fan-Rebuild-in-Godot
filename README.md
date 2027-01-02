# LEGO Racers 2 – Fan Rebuild in Godot

🇩🇪 [Deutsch](#deutsch) · 🇬🇧 [English](#english) · 📜 [Changelog](CHANGELOG.md)

![Sandy Bay](docs/screenshots/sandy.jpg)

| | |
|---|---|
| ![Dino Island](docs/screenshots/dino.jpg) | ![Mars](docs/screenshots/mars.jpg) |
| ![Arctic](docs/screenshots/arctic.jpg) | ![Xalax](docs/screenshots/xalax.jpg) |
| ![Beach / Strand](docs/screenshots/story.jpg) | ![Car builder / Autobaukasten](docs/screenshots/builder.jpg) |
| ![Main menu / Hauptmenü](docs/screenshots/menu.jpg) | ![Water / Wasser](docs/screenshots/water.jpg) |

---

<a id="deutsch"></a>
# 🇩🇪 Deutsch

**Ein inoffizieller Fan-Nachbau von *LEGO Racers 2* (2001) in der freien Engine [Godot 4](https://godotengine.org/).**

> ⚠️ **Dieses Repository enthält keine Originaldateien.** Keine Modelle, Texturen, Klänge, Musik, Texte oder Programme
> des Originals. Zum Spielen brauchst du **dein eigenes Originalspiel**; das mitgelieferte Menü holt die Daten daraus auf
> deinen Rechner. Diese Daten bitte nicht weitergeben.

> 🐞 **Noch viele Fehler:** Das Spiel ist in Arbeit. Rechne mit Abstürzen, Grafikfehlern und Stellen, die sich anders
> verhalten als im Original. Fehler bitte unter [Issues](https://github.com/derbayanbua/Lego-Racers-2---Fan-Rebuild-in-Godot/issues) melden, am besten mit Grafikkarte, Welt und Strecke.
> Stürzt das Spiel ab, hilft oft **7 – Spiel abgesichert starten** in `START.bat`. Das Protokoll liegt unter
> `%APPDATA%\Godot\app_userdata\LEGO Racers 2 - Private Rebuild\logs\godot.log`.

## In drei Schritten spielen

1. Das fertige Paket unter [Releases](https://github.com/derbayanbua/Lego-Racers-2---Fan-Rebuild-in-Godot/releases/latest) oder dieses
   Repository (**Code → Download ZIP**) herunterladen und entpacken. Windows 10/11, 64 Bit, etwa 6 GB freier Platz.
2. **`START.bat`** doppelklicken und **1 – Alles exportieren** wählen. Das Menü sucht das installierte Originalspiel oder
   fragt nach dem Ordner.
3. **3 – Spiel starten** wählen.

Installiert werden muss nichts: Node.js und Godot lädt das Menü bei Bedarf von den offiziellen Seiten, prüft die
Prüfsumme und legt beides portabel in `tools/portable` ab. Der Originalordner wird nur gelesen. Bricht der Export ab, macht
ein neuer Start an derselben Stelle weiter.

Getestet mit einer Windows-Fassung des Spiels. Der Export prüft die Quelldateien; eine abweichende Ausgabe kann er deshalb
ablehnen.

## Classic oder Modified

Unter **Optionen → Spielversion** wählst du, wie du spielen willst:

| | Classic | Modified |
|---|---|---|
| Fahrphysik, Waffen, Gegner, Strecken, Abenteuer | wie im Original | wie im Original |
| Grafik | Beleuchtung und Oberflächen wie 2001 | echte Sonne mit Schatten, Boden mit echter Oberfläche, Gras und Steinchen, glänzende Steine, Wasser mit Tiefe, Brandung und Spiegelung, Dunst, Leuchten |
| Eigene Autos | bis 35 Steine, nur Aussehen | bis 60 Steine; Gewicht und Teile verändern das Fahrverhalten |
| Splitscreen | Autos auffüllen wie im Original (4 bis 8) | 0 bis 6 Computergegner, eigene Zusatzstrecke |
| Realistische Antriebe | – | wahlweise |

## Umfang

- **Abenteuer** von Sandy Bay über Dino Island, Mars und Arctic bis Xalax, mit Herausforderern, Bossen, Filmen und Abspann
- **Welten frei erkunden:** goldene Steine, Bonusspiele, Leute ansprechen, Sprungpunkte
- **Alle 23 Strecken**, Einzelrennen, Zeitrennen mit Bestzeiten und Geisterauto, Liga und Kampf
- **Splitscreen** für 1 bis 4 Spieler
- **Netzwerkspiel (LAN)** für 2 bis 4 Rechner: Einzelrennen, Liga und Kampf. Im Modus „Modified“ unter „Netzwerk“: einer wählt
  „Host“, die anderen treten bei. Beim ersten Mal fragt die Windows-Firewall; für private Netzwerke zulassen (UDP 24610 und 24611).
- **Auto- und Figurenbaukasten**
- Alle Waffen und Extras, Steinverlust bei Treffern, Boxen, Wiederholung nach dem Rennen

Noch nicht enthalten: Abenteuer zu mehreren und Spiel über das Internet.

## Quality of Life

- Spielversion **Classic / Modified** jederzeit umschaltbar
- **Aufholhilfe** wie im Original, in den Optionen abschaltbar
- Sprache **Deutsch / Englisch** in den Optionen umschaltbar, auch für die ergänzten Texte
- Grafikstufen von Niedrig bis Ultra, Breitbild, Vollbild, Renderskalierung, Kantenglättung; Originaltexturen in
  vierfacher Auflösung
- Computergegner im Splitscreen wählbar, bis zu vier Spieler, Tastatur und Controller gemischt
- Tasten für alle vier Spieler frei belegbar, Vibration
- Spielstände werden vor „Neues Spiel“ gesichert (bis zu drei Sicherungen)
- Autobaukasten mit Bildpalette, Suche, Farbwahl, Ziehen und Einrasten per Maus, Spiegelbau, Rückgängig/Wiederholen, mehr
  Steinen, Gewicht und Teilen für Motor, Reifen und Schild
- Pausemenü, Neustart per Taste, wählbare Ansicht, Fotofunktion

## Steuerung

| | Gas | Rückwärts | Links / Rechts | Bremse | Feuer | Turbo | Umsehen |
|---|---|---|---|---|---|---|---|
| Spieler 1 | W | S | A / D | Leertaste | E | Umschalt | Q |
| Spieler 2 | ↑ | ↓ | ← / → | Num 0 | Num 1 | Num Enter | Num 2 |
| Spieler 3 | I | K | J / L | N | U | M | O |
| Spieler 4 | Num 8 | Num 5 | Num 4 / 6 | Num + | Num 7 | Num - | Num 9 |

Controller: rechter Trigger Gas, linker Trigger Bremse, Stick lenken, A Gas, X rückwärts, B Feuer, LB Turbo, Y umsehen.
Esc Pause · F2 Ansicht · F5 Neustart · F10 Foto. Alles änderbar unter **Optionen → Steuerung**.

## Voraussetzungen

Für den Look „Modified“ eine Grafikkarte mit Vulkan oder Direct3D 12. Auf schwächeren Rechnern hilft eine niedrigere
Grafikstufe oder der Start mit `--rendering-method gl_compatibility`.

## Haftungsausschluss und Rechteinhaber

Dies ist ein **unabhängiges, nicht kommerzielles Fanprojekt**. Es steht in keiner Verbindung zur LEGO Gruppe, zu
Attention to Detail oder zu anderen Rechteinhabern des Originalspiels und wird von ihnen weder unterstützt noch gebilligt.

- **LEGO®** ist eine Marke der LEGO Gruppe. *LEGO Racers 2*, seine Figuren, Grafiken, Klänge und Musik gehören ihren
  jeweiligen Rechteinhabern. Das Originalspiel wurde von Attention to Detail entwickelt und von LEGO Software veröffentlicht.
- Der Programmcode ist neu geschrieben. Das Verhalten wurde durch Untersuchung des Originals nachgebildet, damit eigene
  Originaldaten auf heutigen Rechnern nutzbar bleiben.
- Die Bilder in dieser Beschreibung zeigen das laufende Projekt mit Daten eines eigenen Originalspiels.
- Benutzung auf eigene Gefahr, ohne jede Gewährleistung.

**Rechteinhaber:** Bei Bedenken zu Inhalten oder zum Projekt bitte ein
[Issue](https://github.com/derbayanbua/Lego-Racers-2---Fan-Rebuild-in-Godot/issues) öffnen. Beanstandete Inhalte werden geprüft
und entfernt.

[Godot Engine](https://godotengine.org/license) und [Node.js](https://github.com/nodejs/node/blob/main/LICENSE) stehen unter ihren
eigenen Lizenzen und sind nicht Teil dieses Repositorys. Das Projekt entsteht mit Unterstützung durch KI-Werkzeuge.

---

<a id="english"></a>
# 🇬🇧 English

**An unofficial fan rebuild of *LEGO Racers 2* (2001) in the free engine [Godot 4](https://godotengine.org/).**

> ⚠️ **This repository contains no original files.** No models, textures, sounds, music, texts or programs of the original.
> To play you need **your own copy of the original game**; the included menu gets the data from it onto your computer.
> Please do not pass that data on.

> 🐞 **Still many bugs:** the game is work in progress. Expect crashes, graphics errors and things that behave differently
> from the original. Please report bugs under [Issues](https://github.com/derbayanbua/Lego-Racers-2---Fan-Rebuild-in-Godot/issues), ideally with graphics card, world and track.
> If the game crashes, try **7 – Start the game in safe mode** in `START.bat`. The log is in
> `%APPDATA%\Godot\app_userdata\LEGO Racers 2 - Private Rebuild\logs\godot.log`.

## Play in three steps

1. Download the ready-made package from [Releases](https://github.com/derbayanbua/Lego-Racers-2---Fan-Rebuild-in-Godot/releases/latest) or
   this repository (**Code → Download ZIP**) and unpack it. Windows 10/11, 64 bit, about 6 GB of free space.
2. Double-click **`START.bat`** and choose **1 – Export everything**. The menu looks for the installed original game or asks
   for its folder.
3. Choose **3 – Start the game**.

Nothing has to be installed: when needed, the menu downloads Node.js and Godot from their official sites, verifies the
checksum and keeps both portable in `tools/portable`. The original folder is only read. If the export stops, starting it again
continues at the same place.

Tested with one Windows release of the game. The export verifies the source files, so it may refuse a different release.

## Classic or Modified

Under **Options → Spielversion** (game version) you choose how to play:

| | Classic | Modified |
|---|---|---|
| Car physics, weapons, opponents, tracks, adventure | as in the original | as in the original |
| Graphics | lighting and surfaces as in 2001 | real sun with shadows, ground with a real surface, grass and pebbles, glossy bricks, water with depth, surf and reflections, haze, glow |
| Own cars | up to 35 bricks, looks only | up to 60 bricks; weight and parts change the handling |
| Splitscreen | filled up with cars as in the original (4 to 8) | 0 to 6 computer opponents, an extra track |
| Realistic drivetrains | – | optional |

## What is in it

- **Adventure** from Sandy Bay through Dino Island, Mars and Arctic to Xalax, with challengers, bosses, films and credits
- **Explore the worlds freely:** golden bricks, bonus games, people to talk to, jump points
- **All 23 tracks**, single races, time attack with best times and ghost car, league and battle
- **Splitscreen** for 1 to 4 players
- **Network game (LAN)** for 2 to 4 computers: single race, league and battle. In "Modified" mode under "Network": one chooses
  "Host", the others join. The Windows firewall asks the first time; allow it for private networks (UDP 24610 and 24611).
- **Car and figure builder**
- All weapons and pickups, bricks lost on hits, pits, replay after the race

Not included yet: a shared adventure and play over the internet.

## Quality of life

- Game version **Classic / Modified**, switchable at any time
- **Catch-up help** as in the original, can be switched off in the options
- Language **German / English**, switchable in the options, including the added texts
- Graphics levels from low to ultra, wide screen, full screen, render scale, anti-aliasing; original textures at four
  times the resolution
- Selectable number of computer opponents in splitscreen, up to four players, keyboard and controllers mixed
- Free key bindings for all four players, vibration
- Saves are backed up before a new game (up to three backups)
- Car builder with picture palette, search, colour choice, drag and snap by mouse, mirrored building, undo/redo, more
  bricks, weight and parts for engine, tyres and shield
- Pause menu, restart key, selectable view, photo key

## Controls

| | Accelerate | Reverse | Left / right | Brake | Fire | Turbo | Look back |
|---|---|---|---|---|---|---|---|
| Player 1 | W | S | A / D | Space | E | Shift | Q |
| Player 2 | ↑ | ↓ | ← / → | Num 0 | Num 1 | Num Enter | Num 2 |
| Player 3 | I | K | J / L | N | U | M | O |
| Player 4 | Num 8 | Num 5 | Num 4 / 6 | Num + | Num 7 | Num - | Num 9 |

Controller: right trigger accelerate, left trigger brake, stick steer, A accelerate, X reverse, B fire, LB turbo, Y look back.
Esc pause · F2 view · F5 restart · F10 photo. Everything can be changed under **Options → Controls**.

## Requirements

The look "Modified" needs a graphics card with Vulkan or Direct3D 12. On weaker computers choose a lower graphics level or
start with `--rendering-method gl_compatibility`.

## Disclaimer and rights holders

This is an **independent, non-commercial fan project**. It is not affiliated with, supported or endorsed by the LEGO Group,
Attention to Detail or any other rights holder of the original game.

- **LEGO®** is a trademark of the LEGO Group. *LEGO Racers 2*, its characters, graphics, sounds and music belong to their
  respective rights holders. The original game was developed by Attention to Detail and published by LEGO Software.
- The program code is newly written. Its behaviour was modelled by studying the original, so that your own original data stays
  usable on today's computers.
- The pictures in this description show the running project with data from an own copy of the original game.
- Use at your own risk, without any warranty.

**Rights holders:** if you have concerns about any content or the project, please open an
[issue](https://github.com/derbayanbua/Lego-Racers-2---Fan-Rebuild-in-Godot/issues). Contested content will be reviewed and removed.

[Godot Engine](https://godotengine.org/license) and [Node.js](https://github.com/nodejs/node/blob/main/LICENSE) are covered by their
own licenses and are not part of this repository. The project is made with the help of AI tools.
