# WebcamWizard – App-Symbol als Ebenen

Alle SVGs liegen im 1024×1024-Rahmen an ihrer endgültigen Position (in Icon Composer: Position 0/0, Skalierung 1). Sie bestehen aus flachen Formen und einfachen Farbfüllungen ohne Filter. Glas, Schatten und Glanz fügt Icon Composer selbst hinzu.

| Datei | Inhalt |
|---|---|
| `01-hintergrund.svg` | Fläche in Indigo (#35297A), optional; alternativ in Icon Composer eine Hintergrundfarbe wählen |
| `02-kamera.svg` | Kameragehäuse, Sucher, Blitzfenster, Objektiv |
| `03-spinnennetz-blitz.svg` | Blitz als Spinnennetz, fächert vom Blitzfenster nach oben auf |
| `04-zauberstab.svg` | Zauberstab, schräg über der Kamera |
| `05-funkeln.svg` | Funkeln an der Spitze des Zauberstabs |

## Empfohlene Gruppen in Icon Composer (von vorne nach hinten)

1. **Zauber**: `05-funkeln`, `04-zauberstab`. Schatten neutral, etwa 55 %.
2. **Kamera**: `02-kamera`. Schatten neutral, etwa 50 %.
3. **Blitz**: `03-spinnennetz-blitz`. Schatten „Ebenenfarbe“, leichte Transluzenz (etwa 15 %).
4. **Hintergrund**: `01-hintergrund`. Ohne Schatten und ohne Glanz. Alternativ die Ebene weglassen und die Hintergrundfarbe im Dokument setzen.

## Fertiges Dokument

`Icon/Base.lproj/WebcamWizard.icon` ist als App-Symbol eingebunden (`ASSETCATALOG_COMPILER_APPICON_NAME = WebcamWizard` in `project.yml`). Es wurde in Icon Composer überarbeitet und weicht inzwischen von den Ebenen oben ab. Aktueller Aufbau (von vorne nach hinten):

1. `05-funkeln.svg`: Funkeln in Gelb, Glas.
2. `04-zauberstab.svg`: Zauberstab, ausgeblendet.
3. `Kamera-Simpel.svg`: vereinfachte Kamera (dunkel, im dunklen Modus hell). Daneben `Kamera.svg`, ausgeblendet.
4. Leere Gruppe „Group“.
5. `web.svg`: Spinnennetz hinter der Kamera.

Den Hintergrund liefert die Füllung des Dokuments (Verlauf in Blauviolett), `01`–`03` werden nicht mehr verwendet. Nach Änderungen `xcodegen generate` ausführen und neu bauen.

Ebenen neu erzeugen (überschreibt die SVGs hier und im `.icon`; Achtung, das passt nicht mehr zum überarbeiteten Dokument):

```sh
python3 docs/icon-layers/make_icon.py docs/icon-layers Icon/Base.lproj/WebcamWizard.icon
```

Vorschau rendern (Kommandozeilenwerkzeug von Icon Composer):

```sh
"/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool" \
  Icon/Base.lproj/WebcamWizard.icon --export-image --output-file docs/WebcamWizard-icon-512.png \
  --platform macOS --rendition Default --width 512 --height 512 --scale 1
```
