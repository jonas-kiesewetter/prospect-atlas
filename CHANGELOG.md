# Prospect Atlas 1.0.0

First public release for Windows. [Installation and rollback](INSTALL.md)

- English and German interface with bilingual search. Switch languages from the minimap settings.
- Automatic, read-only local prospect import. Updated placements appear after the map closes.
- A zoomable map, per-world notes, custom icons and routes. The minimap shows a direction arrow while the compass shows your destination and distance.
- Surface ore filters, recorded cave entrances, geysers and supported infrastructure.
- Steam library detection, local backups and rollback for the Windows package.

## Test coverage

The in-game check used the 0.5 release candidate on a locally hosted Olympus world with ICARUS build 161811 and UE4SS 4.0.0. Version 1.0.0 uses the same gameplay and setup logic with updated version labels. The test covered an upgrade with existing optional terrain data, startup, automatic import, the English and German interface, the surface copper filter, mouse wheel zoom and a saved drill destination on the compass and minimap. The player stayed stationary.

The separate Windows setup test uses isolated folders for installation, upgrade and rollback. A clean in-game start without previous local Atlas data, other maps, multiplayer and extended sessions remain unverified.

## Known limitations

- The first import can take several seconds. The test world took about 15 seconds. Wait for the first local save on a new prospect.
- Some long target names are shortened on the compass. The grid and distance remain visible.
- Mission markers depend on what the HUD exposes. No active mission was available for this test. Press **F6** on the map to compare with the original.
- Detailed relief, complete cave surveys and individual ore slots require optional locally generated data. Live depletion detection still needs field testing.
- Local JSON files are limited to 32 MiB and uncompressed prospect data to 64 MiB. Worlds with the same name on the same map can share a journal. Keep separate backups for such worlds.
