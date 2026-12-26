# Lokale Daten für Prospect Atlas

**TL;DR** Atlas liest die lokale Welt beim Spielen automatisch. Diese optionalen Python-Werkzeuge sind nur für eine manuelle Auswertung von Sicherungen oder eigene Daten nötig. Die optionalen Werkzeuge für zusätzliche Höhlendetails und Relief sind für fortgeschrittene Nutzer gedacht. [Zur Schnellinstallation](../INSTALL.md)

## Grunddaten

Die Werkzeuge verwenden Python 3.11 oder neuer und für die optionalen Erzeuger .NET 8. Ein vorhandener [IcarusDataMiner](https://github.com/CrystalFerrai/IcarusDataMiner)-Build mit CUE4Parse und funktionierender lokaler ICARUS-Datenquelle wird vorausgesetzt. Die Werkzeuge sind für Olympus und den hier geprüften Build 161811 ausgelegt. Bei anderen Builds müssen insbesondere die Datenstruktur und die Koordinaten neu geprüft werden.

| Werkzeug | Eingaben und Ausgabe im Atlas-Ordner |
|---|---|
| `import_world.py` | Liest eine oder mehrere Sicherungen und die CSV-Dateien aus `Caves/Data`. Erstellt `world.tsv`, `machines.tsv` und mit Höhlendaten `terrain.tsv`. Der Import ersetzt die bisherige Liste für alle angegebenen Welten zusammen. |
| `extra.py build` | Liest die Ausgaben von Caves, Exotics und Drops. Erstellt `extra.tsv` mit Höhlengrößen, möglichen Exotenstellen und Landezonen. |
| `extra.py import` | Nimmt eigene CSV-Dateien mit `name,x,y,z,icon,description` oder GeoJSON mit Punkten in lokalen Spielkoordinaten entgegen. Die letzten drei CSV-Spalten sind optional. Gleiches X und Y ersetzt die bisherige Stelle in dieser Welt. Keine GPS-Koordinaten. |
| `import_veins.py` | Ordnet Vorlagenplätze und echte Blockobjekte über Typ, 3D-Position und eindeutige ID zu. Erstellt `veins.tsv` und den letzten Abgleich `mined.tsv`. Nur einen Spielstand je Aufruf angeben. |
| [Symbole](symbols/README.md) | Legt die generierten PNGs mit Suchindex und Lizenz im Unterordner `symbols` ab. |
| `relief` | Erzeugt die optionale topografische Ebene im Unterordner `detail/Terrain_016`. |

### Daten für den Blockabgleich

In einer Arbeitskopie von IcarusDataMiner die Änderung [CaveSlots.patch](CaveSlots.patch) mit `git apply --check --ignore-space-change` prüfen und mit `git apply --ignore-space-change` anwenden. Den lokalen Miner [VoxelSurvey.cs](VoxelSurvey.cs) und für das Relief [ReliefMiner.cs](relief/ReliefMiner.cs) in das Projekt IcarusDataMiner übernehmen. Mit dem bisherigen lokalen Buildverfahren kompilieren. Die Miner **Caves**, **VoxelSurvey** und gegebenenfalls **Relief** auf der lokalen Spieldatenquelle ausführen. Die modifizierte Caves-Ausgabe enthält neben den normalen CSV-Dateien eine Tabelle `caveslots.tsv`. VoxelSurvey liefert `placements.tsv`, Relief liefert `survey.dm`. Die Änderung betrifft das Auswertungsprogramm und erfordert keine Schreibzugriffe auf die Spieldaten.

Beispiel für die Eingabepfade relativ zum Arbeitsverzeichnis. Die Zieldateien zunächst in einem getrennten Ordner aufbauen. Erst bei beendetem Spiel nach einer Sicherung installieren.

```powershell
python tools/import_world.py "Backup/MyProspect.json" --caves Survey/Caves/Data --output Stage
python tools/extra.py build --miner Survey --caves Survey/Caves/Data --output Stage
python tools/import_veins.py "Backup/MyProspect.json" --placements Survey/placements.tsv --slots Survey/caveslots.tsv --caves Survey/Caves/Data/Terrain_016.csv --output Stage
python tools/extra.py import MeineOrte.csv --prospect "MyProspect" --unit cm --output Stage
dotnet run -c Release --project tools/relief/Relief.csproj -- Survey/survey.dm Stage/detail/Terrain_016 4 5 6 7
```

Der letzte Schritt benötigt etwa 5,1 GB für die Kacheln. Bei einer Kopie auf ein weiteres Laufwerk zusätzlichen Platz einplanen. Die persönliche Weltkennung, Einstellungen, Notizen und Route verbleiben in den lokalen Atlas-Dateien. Keine Spielstände, generierten Koordinaten, Kacheln oder privaten Journale veröffentlichen.

## Optionaler Abgleich nach einem Autosave

Der normale Lua-Code prüft nahe Blöcke direkt im Spiel. Ob alle Statuswechsel zuverlässig gemeldet werden, muss die reale Sitzung zeigen. Für einen ergänzenden Test kann der separate Python-Prozess mit dem Parameter `--watch` anstelle eines einmaligen Durchlaufs von `import_veins.py` verwendet werden. Dazu die lokale Weltdatei als Quelle und das passende Atlas-Verzeichnis als Ziel wählen. Das Hilfsprogramm prüft alle fünf Sekunden das Änderungsdatum und liest frühestens zwei Sekunden nach einer Änderung. Es prüft Dateilänge, vollständige Dekompression, Welt und Objektpfad. Die Zuordnung wird beim Start erzeugt, danach aktualisiert der Prozess nur die Atlas-Datei `mined.tsv` durch atomaren Austausch.

Bei aktivem Auto-Import hat der direkt gelesene Spielstand Vorrang. Nur ohne diesen Import prüft Atlas die manuelle Datei alle 240 Aktualisierungen. Ein älterer Stand hat keinen Vorrang vor einer jüngeren Beobachtung. Eine manuelle Einstellung bleibt aktiv, bis sie wieder auf Auto gestellt wird. Mit **Strg+C** endet der separate Prozess. Kein Autostart und kein Dienst werden eingerichtet.

## Grenzen

Der Abgleich nutzt nur reguläre Erzblöcke, deren Objektpfad und Position zur lokalen Höhlenvorlage passen. Er ignoriert Missionsblöcke, Eingangsbarrieren, Oberflächensteine und Tiefenerz. Pro gespeicherter Weltkennung kann der letzte Abgleich ergänzt werden. Wurde eine Welt unter demselben Namen neu angelegt, die zugehörigen alten Journaldateien vorab getrennt archivieren. Der [UE4SS-Enumzugriff](https://docs.ue4ss.com/lua-api/classes/uenum.html) wertet benannte Spielzustände aus. Bei fehlender Funktion bleibt der Stand ungeprüft oder auf dem letzten bekannten Wert.
