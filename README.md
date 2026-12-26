![Prospect Atlas for ICARUS. Pick a point. Follow the compass.](docs/cover.png)

# Prospect Atlas for ICARUS

**[Download Prospect Atlas 1.0.0 for Windows](https://github.com/jonas-kiesewetter/prospect-atlas/releases/download/v1.0.0/ProspectAtlas-1.0.0-Windows.zip)** · [English guide](INSTALL.md#english) · [Deutsche Anleitung](INSTALL.md#deutsch) · [Release notes](CHANGELOG.md)

Need copper for your next drill? Open **M → Deep ore → Copper**, pick a deposit and double-click its marker. Follow the arrow on your minimap and check the remaining distance on your compass. Atlas uses the map textures from your own game and reads the local prospect you are hosting.

## Get started

1. Close ICARUS, wait for Steam to sync and extract the **Windows ZIP** into an empty folder. The source archives omit the generated symbols.
2. Run **Install.cmd** and check the detected game folder. Setup backs up local saves and reuses a matching UE4SS 4.0.0. If needed, approve the separate loader download or supply its official ZIP offline.
3. Host a local Olympus world. Allow a few seconds for the initial import, then press **M**. Open **F8** during play to choose English, Deutsch or Auto. **F6** shows the original map from the map menu.

**Deutsch** · Schließe ICARUS, entpacke das Windows-ZIP und starte **Install.cmd**. Lade anschließend deine lokale Welt. Mit **M → Tiefenerz → Kupfer** siehst du die oberirdischen Vorkommen. Ein Doppelklick setzt dein Ziel. **F8** öffnet die Sprach- und Minimap-Einstellungen.

## What you can do

| Goal | How |
|---|---|
| Find your way back | Right-click to add a marker, write a note, choose from 4,004 symbols or measure a route. Atlas keeps a journal for each prospect. |
| Read the terrain | Scroll to zoom, press **F5** to locate yourself and use the grid to share a location. |
| Keep the view clear | **F8** moves and resizes the minimap. **F9** hides it. **F7** and **F10** change its range. |
| Locate resources | Search in either language. Filter surface deposits by ore type. Look up recorded cave entrances, oil, enzymes and supported machines. |
| Undo the installation | Close the game and run **Rollback.cmd** from the extracted folder. The rollback preserves gameplay progress. |

## Compatibility and privacy

Tested on **Windows x64, Steam, ICARUS 161811, UE4SS 4.0.0** in a locally hosted Olympus world. Game updates may affect compatibility. The map can reveal unexplored areas. Mission coverage and live mining detection are experimental. A joining client cannot import the remote host's save.

The mod runs offline. It reads your active local save without writing to it. Setup stores numeric account folder names locally to locate saves. Keep your backups, logs, journals and `accounts.txt` private.

An ordinary installation shows entrances recorded by your save. Full cave surveys, individual block templates and detailed relief require [optional local data](tools/README.md). The distribution excludes game textures and the Icarus Intel database.

## Build the Windows package

Generate the [pinned symbols](tools/symbols/README.md), then run the following command at the repository root with Python 3.11 or newer. Python is only needed for development or optional data tools.

```sh
python tools/package.py tools/symbols/symbols dist/ProspectAtlas-1.0.0-Windows.zip
```

The packager selects named modules and symbols from source and writes a SHA-256 file alongside the ZIP. Keep your installed mod folder separate from the source tree.

## Credits

Based on [Icarus Minimap](https://github.com/javidigani/icarus-minimap), [Icarus Cairn Atlas](https://github.com/javidigani/icarus-cairn-atlas) and [Icarus Orbital Notepad](https://github.com/javidigani/icarus-orbital-notepad) by javidigani and contributors. Additional data tools target [IcarusDataMiner](https://github.com/CrystalFerrai/IcarusDataMiner) by Crystal Ferrai. Marker glyphs come from [Google Material Symbols](https://github.com/google/material-design-icons). [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) is distributed separately.

See [LICENSE](LICENSE) and [NOTICE](NOTICE) for Apache 2.0 terms and source revisions. OpenAI Codex contributed code, interface design, tests and documentation. The cover illustrates fictional terrain. This is an independent community project with no affiliation to RocketWerkz or Icarus Intel.
