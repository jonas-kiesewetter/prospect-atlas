# Material Symbols Rounded für Prospect Atlas

## TL;DR

Dieses Werkzeug erzeugt aus der Google-Schrift 4.004 weiße, transparente PNG-Symbole mit je 64 × 64 Pixeln. Der Suchindex enthält alle 4.304 offiziellen Namen und zusätzliche Suchbegriffe für 153 Einträge. Zum Spielen reichen die erzeugten Dateien. Die Schrift und .NET werden nur zum Erstellen benötigt.

## Herkunft und Lizenz

Die [Dokumentation von Google](https://developers.google.com/fonts/docs/material_symbols) nennt die Apache-Lizenz 2.0. Die [Quellversion der Schrift und der Codepoint-Liste](https://github.com/google/material-design-icons/tree/10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7/variablefont) und die [Lizenz](https://github.com/google/material-design-icons/blob/10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7/LICENSE) stammen aus dem Repository `google/material-design-icons` im Commit `10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7`.

Das Werkzeug nutzt die Standardachsen der variablen Schrift `MaterialSymbolsRounded[FILL,GRAD,opsz,wght].ttf`. SkiaSharp rendert die Glyphen zentriert mit einer maximalen Ausdehnung von 58 Pixeln. Der transparente Rand beträgt dadurch mindestens drei Pixel. Der Export enthält die unveränderte Lizenz und einen Änderungshinweis. Beide Dateien bei der Weitergabe zusammen mit den Symbolen belassen.

## Neu erstellen

Getestet mit Windows x64, .NET SDK 8.0.428 und SkiaSharp 3.119.4. In PowerShell im Verzeichnis `tools/symbols` ausführen. Für jeden Lauf ein neues oder leeres Ausgabeverzeichnis angeben.

```powershell
dotnet restore Symbols.csproj --locked-mode
dotnet run --project Symbols.csproj --configuration Release --no-restore -- .\cache .\symbols .\aliases.txt
```

Der erste Lauf lädt NuGet-Pakete und drei Dateien von Google über GitHub. Spätere Läufe verwenden die vorhandenen Pakete und die Dateien im Cache. Das Werkzeug prüft die SHA-256-Werte der Eingaben bei jedem Lauf.

| Datei im Cache | SHA-256 |
| --- | --- |
| `ttf` | `7E74E36533CCEE12C2B81E75BFCF3CCF123D3BB7E7E46D65D94445F23DB0C97C` |
| `codepoints` | `A7404D9E5A1B63F496CF05ACE45D386075886B5A7F123FBA9F29527CB6006FDE` |
| `LICENSE` | `58D1E17FFE5109A7AE296CAAFCADFDBE6A7D176F0BC4AB01E12A689B0499D8BD` |

## Suchindex

`symbols.tsv` ist UTF-8 ohne BOM und ohne Kopfzeile. Jede Zeile hat drei durch Tabulatoren getrennte Felder.

1. Der Unicode-Codepoint in kleinen Hexziffern ohne Präfix ist zugleich der Dateiname ohne `.png`. Die ID bleibt auch bei Änderungen der Aliasliste gleich.
2. Der englische Hauptname bevorzugt Namen aus `aliases.txt`. Bei Gleichstand entscheidet die Länge, dann die alphabetische Reihenfolge.
3. Durch Leerzeichen getrennte Begriffe enthalten alle weiteren Google-Namen mit gleichem Codepoint, eigene Suchbegriffe und die Einzelwörter der englischen Namen.

In `aliases.txt` pro Zeile zuerst den offiziellen Namen und danach Suchwörter mit Leerzeichen eintragen. Das Werkzeug lehnt unbekannte Namen ab. Für Geysire verweist die Suche etwa auf `mountain_steam` mit der Datei `f282.png`. Für Höhlen findet sie unter anderem `terrain` mit der Datei `e564.png`.
