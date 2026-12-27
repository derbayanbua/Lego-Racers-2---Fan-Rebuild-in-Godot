# Changelog

## 1.0.2 (28.12.2026)

**DE**
- **Engine:** Godot 4.7.2 statt 4.7.1. Die neue Version behebt einen Absturzfehler der Engine, der auch fertige Spiele
  treffen konnte.
- `START.bat` lädt für den Start aus dem Quellcode ebenfalls Godot 4.7.2.

**EN**
- **Engine:** Godot 4.7.2 instead of 4.7.1. The new version fixes an engine crash that could also hit finished games.
- `START.bat` also downloads Godot 4.7.2 when the game is started from the source code.

## 1.0.1 (27.12.2026)

**DE**
- **Grafiktreiber:** Das Spiel nutzt unter Windows jetzt Direct3D 12 statt Vulkan, das soll Abstürze vermeiden. Vulkan bleibt der Ersatz, wenn
  die Grafikkarte kein Direct3D 12 kann.
- **Abgesicherter Start:** neuer Punkt 7 in `START.bat`, startet mit einfacherer Grafik über OpenGL, falls das Spiel
  abstürzt.
- README: Hinweis auf bekannte Fehler und wo das Protokoll liegt.

**EN**
- **Graphics driver:** on Windows the game now uses Direct3D 12 instead of Vulkan, which should avoid crashes. Vulkan stays the fallback for graphics
  cards without Direct3D 12.
- **Safe start:** new entry 7 in `START.bat`, starts with simpler graphics over OpenGL if the game crashes.
- README: note about known bugs and where to find the log.

## 1.0.0 (26.12.2026)

**DE**
- **Erste öffentliche Fassung.** Das Repository enthält keine Originaldateien.
- **Konsolenmenü `START.bat`:** holt alle Spieldaten aus dem eigenen Originalspiel, lädt Node.js und Godot portabel und
  startet das Spiel.
- **Spielversion Classic / Modified:** Classic bleibt so nah wie möglich am Original, Modified bringt die Verbesserungen.
- **Neue Grafik (Modified):** Sonne mit Schatten, glänzende Steine, Boden mit Struktur, Wasser mit Spiegelung, Dunst und
  Leuchten; je nach Grafikstufe Umgebungsverdeckung, Spiegelungen und indirektes Licht. Dunst, Umgebungslicht und
  Spiegelungen richten sich nach dem Himmel der jeweiligen Welt.
- **Startampel:** stand in vier Welten doppelt und flimmerte; jetzt ist sie sauber zu sehen.
- **Beenden:** Das Spiel stürzt beim Verlassen nach einem Rennen nicht mehr ab.
- **Autobaukasten:** Gewicht, Motor, Reifen und Schild wirken wieder auf Tempo, Beschleunigung und Bremsweg, genau so
  stark, wie der Baukasten es anzeigt.

**EN**
- **First public version.** The repository contains no original files.
- **Console menu `START.bat`:** gets all game data from your own copy of the original, downloads Node.js and Godot as
  portable versions and starts the game.
- **Game version Classic / Modified:** Classic stays as close to the original as possible, Modified adds the improvements.
- **New graphics (Modified):** sun with shadows, glossy bricks, ground with structure, reflecting water, haze and glow;
  depending on the graphics level ambient occlusion, reflections and indirect light. Haze, surrounding light and
  reflections follow the sky of each world.
- **Start lights:** stood twice in the same place in four worlds and flickered; now they show cleanly.
- **Leaving the game:** no more crash when it is closed after a race.
- **Car builder:** weight, engine, tyres and shield change speed, acceleration and braking again, exactly as much as the
  builder shows.

## 0.8.0 (26.12.2026)

**DE**
- Wiederholung nach dem Rennen, Kameras am Streckenrand, Vorführfahrt im Menü, Ladebilder
- Welten mit Tieren, Wasser, Lava, Wetter und beweglichen Gegenständen; Leute ansprechen, Tore und Sprungpunkte
- Beleuchtung, Staub, Reifenspuren, Funken und Klänge nach dem Original
- Splitscreen für bis zu vier Spieler, Computergegner wählbar

**EN**
- Replay after the race, trackside cameras, demo drive in the menu, loading pictures
- Worlds with animals, water, lava, weather and movable things; people to talk to, gates and jump points
- Lighting, dust, tyre marks, sparks and sounds after the original
- Splitscreen for up to four players, selectable computer opponents

## 0.7.0 (25.12.2026)

**DE**
- Abenteuer durch alle fünf Welten bis zum Abspann, mit Filmen, Bossen, goldenen Steinen und Bonusspielen
- Fahrphysik mit vier Rädern und Gegnerverhalten nach dem Original, Haftung je nach Untergrund
- Figurenbaukasten, Fahrer im Auto, Taxispiel in Sandy Bay
- Name, Tastenbelegung und Vibration je Spieler

**EN**
- Adventure through all five worlds up to the credits, with films, bosses, golden bricks and bonus games
- Four-wheel car physics and opponent behaviour after the original, grip depending on the ground
- Figure builder, driver in the car, taxi game in Sandy Bay
- Name, key bindings and vibration per player

## 0.6.0 (27.11.2026)

**DE**
- Alle Rennstrecken, Liga, Kampf, Zeitrennen mit Bestzeiten
- Alle Waffen und Extras mit Steinverlust, Turbo und Boxen
- Autobaukasten mit den Originalsteinen, Spielstände mit Sicherungen

**EN**
- All race tracks, league, battle, time attack with best times
- All weapons and pickups with lost bricks, turbo and pits
- Car builder with the original bricks, saves with backups
