# WebCamWizard – App-Symbol als Ebenen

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

`Icon/WebCamWizard.icon` ist genau so aufgebaut und als App-Symbol eingebunden (`ASSETCATALOG_COMPILER_APPICON_NAME = WebCamWizard` in `project.yml`). Du kannst es direkt in Icon Composer öffnen und dort Glas, Farben und Schatten feiner einstellen. Danach `xcodegen generate` ausführen und neu bauen.

Ebenen neu erzeugen (überschreibt die SVGs hier und im `.icon`):

```sh
python3 docs/icon-layers/make_icon.py docs/icon-layers Icon/WebCamWizard.icon
```

Vorschau rendern (Kommandozeilenwerkzeug von Icon Composer):

```sh
"/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool" \
  Icon/WebCamWizard.icon --export-image --output-file docs/WebCamWizard-icon-512.png \
  --platform macOS --rendition Default --width 512 --height 512 --scale 1
```
