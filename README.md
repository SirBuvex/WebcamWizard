# LumixCam

Ersatz für die Panasonic „LUMIX Webcam Software (Beta)“, die ab macOS 14.1 nicht mehr läuft.
LumixCam holt das Live-Bild einer **Lumix GH7** über USB (Modus **PC(Tether)**), zeigt es an, stellt es
als Webcam **„LUMIX GH7“** für Zoom, Teams, FaceTime, OBS usw. bereit und steuert die Belichtung vom Mac aus.

## Funktionen

- **Live-Bild** mit bis zu 1280×960 bei 30 fps. Die Größe ist wählbar (640×480, 960×720, 1280×960) und lässt sich bei laufendem Bild wechseln.
- **Virtuelle Kamera mit wählbarem Seitenverhältnis** („Seitenverhältnis der virtuellen Kamera“). Für jedes Verhältnis gibt es eine eigene Kamera mit genau einem Format:

  | Kamera | Format |
  | --- | --- |
  | „LUMIX GH7 16:9“ | 1920×1080 |
  | „LUMIX GH7 4:3“ | 1440×1080 |
  | „LUMIX GH7 1:1“ | 1080×1080 |
  | „LUMIX GH7 9:16“ | 1080×1920 (hochkant) |
  | „LUMIX GH7 21:9“ | 2560×1080 |
  | „LUMIX GH7 3:2“ | 1620×1080 |
  | „LUMIX GH7 4:5“ | 1080×1350 |
  | „LUMIX GH7 Preset A (W:H)“ | aus dem benutzerdefinierten Verhältnis A berechnet (z. B. „Preset A (5:4)“, 1352×1080) |
  | „LUMIX GH7 Preset B (W:H)“ | aus dem benutzerdefinierten Verhältnis B berechnet (z. B. „Preset B (2.35:1)“, 2538×1080) |

  - **Benutzerdefiniertes Seitenverhältnis – Preset A / Preset B:** In der Auswahl stehen unter den festen Formaten in der Gruppe „Benutzerdefiniertes Seitenverhältnis“ die Einträge „Preset A“ und „Preset B“ (mit ihrem aktuellen Verhältnis). Die Eingabefelder liegen im ausklappbaren Bereich „Benutzerdefiniertes Seitenverhältnis“ (standardmäßig eingeklappt; er klappt von selbst auf, wenn ein Preset mit ungültiger Eingabe gewählt wird). Eingeklappt bleibt die Kurzinfo zur gewählten Kamera „Preset A/B“ sichtbar. Zwei frei einstellbare Verhältnisse, je mit eigenen Feldern Breite : Höhe – als Verhältnis (z. B. 5:4, 2.35:1) oder als Pixelmaße (z. B. 1280:1024, je 480–2560 Pixel, hochkant höchstens 1920 hoch). Aus einem Verhältnis wird: kurze Seite 1080, lange Seite passend, höchstens 2560 breit bzw. 1920 hoch; darüber hinaus wird die kurze Seite kleiner, aber nicht unter 480. Alle Maße sind gerade. Der Kameraname zeigt das eingegebene Verhältnis. A und B sind **immer** als Kameras vorhanden (auch wenn in der App gerade etwas anderes gewählt ist) und gleichzeitig nutzbar, z. B. A in Zoom und B in OBS; so lässt sich in der Videocall-App zwischen zwei eigenen Verhältnissen umschalten. Auch wenn A oder B einer Voreinstellung oder einander entsprechen, bleiben es eigene Kameras („Preset A (16:9)“). Die bisherige Einstellung „Eigenes“ wird zu A. Bis Version 1.2 hießen die beiden „Eigenes A“ und „Eigenes B“; Einstellungen und Kamera-IDs bleiben erhalten, nur die Namen ändern sich.
  - **Pixelmaße von A/B:** Die lange Seite weicht ggf. um 2–4 Pixel vom exakten Verhältnis ab (≤ 0,2 % bei 1080p, unsichtbar), z. B. A 16:9 = 1924×1080, B 16:9 = 1922×1080. Grund: Die Erweiterung ordnet jedes Bild über seine Pixelgröße einer Kamera zu – das ist das einzige Merkmal, das nachweislich über den CMIO-Sink ankommt. A hat immer eine gerade, B eine ungerade halbe Summe (Breite + Höhe)/2, und keine nutzt eine Voreinstellungsgröße; so sind alle Größen eindeutig, auch eine alte Größe, die noch gestreamt wird.
  - **Füllen (zuschneiden)** oder **Ganzes Bild (Ränder)** für das gewählte Format.
  - **Passe-partout** (Häkchen, Standard aus) mit Auswahl **Passe-partout-Format** (feste Formate, Preset A/B und „Eigenes …“; Standard 16:9): Die Kamera behält **immer** das gewählte Kameraformat und ihren Namen (z. B. „LUMIX GH7 4:3“, 1440×1080); schwarze Balken lassen darin ein Fenster im Passe-partout-Format frei (z. B. 16:9 in 4:3 → Balken oben/unten; 4:3 in 16:9 → links/rechts). Für Preset A/B gilt das eingegebene Verhältnis – ohne die Grenzen des Kameraformats. „Eigenes …“ zeigt zwei Felder Breite : Höhe (Dezimalkomma erlaubt) für beliebige positive Verhältnisse, auch extreme wie 10:1, 1:8, 32:9 oder 2,76:1 (Standard 32:9); die Grenzen 1:4 bis 5,33:1 und die Pixelgrenzen betreffen nur Kameraformate, das Fenster ist nur mindestens 2 Pixel groß. Bei ungültiger Eingabe (0, leer, negativ) erscheint ein Hinweis und der letzte gültige Wert bleibt. Ist das Passe-partout-Format gleich dem Kameraformat, gibt es keine Balken. „Füllen“/„Ganzes Bild“ gilt für das Fenster zwischen den Balken. Das Passe-partout-Format ist immer sichtbar und wählbar, auch bei ausgeschaltetem Häkchen – dann ändert sich am Stream nichts; so lässt sich der Übergang vorbereiten, das Häkchen blendet die Balken dann animiert ein. Das Passe-partout gehört zum Bildinhalt, nicht zum Format: Ein-/Ausschalten und ein anderes Passe-partout-Format wirken **live** in der Kamera des gewählten Formats, auch während sie genutzt wird – die Balken erscheinen bzw. verschwinden zeitbasiert mit dem gewählten **Übergang** (siehe unten). Ein anderes Kameraformat gilt (wie bisher) erst für neu geöffnete Kameras. Die bisherige Einstellung „Grundformat“ (1.4) wird als Passe-partout-Format übernommen. Die Erweiterung ist dafür unverändert.
  - **Übergang** (ab 1.5): Auswahl unter dem Passe-partout-Format, gilt für Ein-/Ausschalten und für den Wechsel des Passe-partout-Formats, im Stream und in der Vorschau. Standard ist „Standard (sanftes Federn)“ – das bisherige Verhalten (0,8 s, leichtes Nachfedern, kurzer Zoom). Weitere: *Dezent* – Gleiten (0,6 s, Cubic-Ease ohne Federn/Zoom), Einblenden (0,5 s, Balken stehen an der Zielposition, Deckkraft 0→100 %), Mitführen (0,9 s, das Bild skaliert ruhig mit statt mit dem Fenster gestaucht zu werden), Weiche Kante (0,8 s, Innenkante läuft während der Bewegung über ~3,5 % weich aus); *Filmisch* – Kinovorhang (1,4 s, oben/links ~80 ms vor unten/rechts, Ease-out), Abblende (0,8 s, in die Balkenfarbe ab- und wieder aufblenden), Irisblende (1,0 s, Ellipse zieht sich zusammen, öffnet als abgerundetes Rechteck im neuen Format), Vignette (1,2 s, Abdunklung von den Ecken; nur mit dunklen Balkenfarben sinnvoll – die App weist darauf hin); *Verspielt* – Gummiband (1,1 s, kräftige gedämpfte Feder mit Zoom), Wischer (0,7 s, linke/obere Kante zuerst, Fenster kurz nicht zentriert; Richtung wie der Zuschauer sie sieht, auch gespiegelt), Jalousie (0,9 s, je Balken 4 zeitversetzt aufziehende Streifen); *Spektakulär* – Glitch (0,5 s, stufiges Springen zwischen altem und neuem Format mit versetzten Bildstreifen; Hinweis zur Fotosensibilität). **Dauer** per Schieberegler, je Übergang gespeichert (Doppelklick auf „Dauer“: Standardwert). **Balkenfarbe** (Standard Schwarz) gilt global für alle Balken, auch für die Ränder bei „Ganzes Bild“. **▶︎ Vorschau** spielt den Übergang nur in der App-Vorschau ab (aus → ein → aus, bzw. bei eingeschaltetem Passe-partout aktuelles → Vergleichsformat → aktuelles); der Stream bleibt unverändert. Ohne Live View wird dafür ein Testbild gezeigt. Ein neues Ziel mitten im Übergang startet am aktuellen Zustand (Abblende bei der aktuellen Dunkelheit; Einblenden/Jalousie/Glitch beim überwiegenden Format).
  - Sichtbar sind die Kamera der gewählten Voreinstellung, „Preset A“, „Preset B“ und jede Kamera, die gerade genutzt wird. In der Videocall-App muss die passende Kamera „LUMIX GH7 …“ gewählt werden. Die App rendert nur für die gewählte und die gerade genutzten Kameras Bilder.
  - **Wechsel während eines Calls:** Eine Änderung gilt nur für neu geöffnete Kameras. Eine Kamera, die eine App gerade nutzt, bleibt unverändert – gleiches Format, gleicher Zuschnitt bzw. gleiche Ränder –, bis die App sie schließt; die App rendert für sie so lange eigene Bilder weiter (Hinweis „Außerdem in Benutzung“). Danach verschwindet sie bzw. übernimmt die neue Einstellung. Die Kamera für die neue Einstellung erscheint sofort.
  - **Name von A/B:** Der Name einer Kamera lässt sich in CoreMediaIO-Erweiterungen nicht ändern, solange sie existiert (`localizedName` ist schreibgeschützt, es gibt keine Namens-Eigenschaft). Ändert sich das Verhältnis von A oder B, wird die Kamera durch eine mit gleicher ID, neuem Format und neuem Namen ersetzt – sofort, wenn sie nicht genutzt wird, sonst sobald die App sie geschlossen hat. Manche Apps zeigen den neuen Namen/das neue Format erst nach erneutem Auswählen der Kamera oder einem Neustart.
  - Technik: Die App teilt der Erweiterung über eigene Eigenschaften des versteckten Eingangsgeräts das gewählte Format (`lcwf`) und Größe + Verhältnis von A und B (`lccs`, z. B. `A=1352x1080=5:4;B=2538x1080=2.35:1`) mit und liest dort, welche Kameras gerade genutzt werden (`lcst`). Die Bilder ordnet die Erweiterung über ihre Größe der Kamera zu.
- **Vorschau:** Sie zeigt genau das Bild der virtuellen Kamera – mit Balken, Balkenfarbe und Übergängen, gezeichnet mit demselben Code wie der Stream (eigene Renderer-Instanz in reduzierter Auflösung, höchstens 960 Pixel, nichts davon geht an die Kamera). Der weiße Rahmen zeigt das Kameraformat. Bei „Füllen“ ist der abgeschnittene Teil des Kamerabilds daher nicht mehr abgedunkelt zu sehen. Das AF-Feld und Klicks beziehen sich auf das Kamerabild innerhalb des Fensters. Die Statuszeile nennt Kameraformat und Passe-partout-Format (z. B. „4:3 (1440×1080) mit Passe-partout 16:9“).
- **Belichtungsräder** im Stil von Dragonframe: Verschlusszeit, Blende und ISO als drehbare Walzen.
  - Ziehen dreht das Rad. Beim Loslassen rastet es auf einem Wert ein, den die Kamera erlaubt, und schickt ihn dann an die Kamera.
  - **Bänder zwischen den Rädern** verschieben zwei Werte gemeinsam, die Helligkeit bleibt gleich:
    - oben: Zeit + ISO
    - zwischen Zeit und Blende: Zeit + Blende
    - zwischen Blende und ISO: Blende + ISO
    - unten: ISO + Zeit
  - **ISO-Schloss** hält ISO und alle Bänder mit ISO fest. **ISO AUTO** steht am rechten Ende des ISO-Rads.
  - **Kopfzeile:** Werte und Lichtwert bei ISO 100 (EV). Bei ISO Auto wird kein EV angezeigt.
  - **Gesperrte Räder:** Lässt die Kamera einen Wert im aktuellen Modus nicht zu, ist das Rad grau und zeigt den aktuellen Wert mit Hinweis, z. B. „Belichtungsmodus S oder M wählen“.
- **Filmmodus mit Verschlusswinkel:** Stellt die Kamera im Kreativ-Video-Modus den Verschluss in Grad ein, steuert das obere Rad den Winkel. Möglich sind die Winkel, die die Kamera anbietet (11°–357°). Die Bildfrequenz leitet die App aus Winkel und Zeit ab.
- **Weißabgleich-Rad:** AWB, dann 2500–10000 K. Voreinstellungen wie Tageslicht oder Bewölkt gibt es über „Weißabgleich-Modus“.
- **Bild (Farbe):** Wirkt auf Vorschau und virtuelle Kamera, in dieser Reihenfolge:
  1. **Bildstil der Kamera:** Farbraum, den die Kamera liefert. Alle 23 Stile der GH7 sind benannt, darunter V-Log, ARRI LogC3, Real Time LUT (kamerainterne LUT) und Hybrid Log Gamma. Unbekannte Codes anderer Modelle erscheinen als „Stil 0x…“.
  2. **Ausgabeprofil Rec.709:** Wandelt V-Log oder ARRI LogC3 automatisch in ein normales Rec.709-Bild um. Dabei werden Log-Kurve und Farbraum umgerechnet, Lichter weich abgerundet, und 18 % Grau landet auf Rec.709-Grau.
  3. **Kontrast, Helligkeit, Sättigung:** Ein Doppelklick auf die Bezeichnung setzt den Regler auf neutral.
  4. **Eigene LUT** als Look obendrauf, gewählt im **LUT-Browser** („Durchsuchen …“):
     - „Importieren …“ nimmt .cube-Dateien, ganze Ordner und ZIP-Pakete, z. B. die LUTs von ARRI oder Panasonic. Unterordner werden als Gruppen angezeigt.
     - Die Bibliothek liegt in `~/Library/Application Support/LumixCam/LUTs`.
     - Ein Klick zeigt die LUT sofort in der Vorschau. Der Stärke-Regler mischt sie mit dem unbearbeiteten Bild, Suche und Rechtsklick-Menü (Finder, Papierkorb) gibt es ebenfalls.
- **Automatische Aktualisierung:** Werden Modus oder Werte an der Kamera geändert, liest die App sie nach etwa 1,5 s neu.
- **Verbindung:**
  - „Neu verbinden“ öffnet die Verbindung zur Kamera neu.
  - Antwortet die Kamera nicht mehr, verbindet die App einmal automatisch neu.
  - Kommt kein Bild, wird der Status orange.
- **Weitere Optionen:**
  - Spiegeln, wirkt auch auf die virtuelle Kamera.
  - Autofokus auslösen.
  - Belichtungskorrektur.
- **Einstellungen (⌘,):**
  - Erscheinungsbild: System, Hell oder Dunkel.
  - Verschlusszeit als Winkel anzeigen, mit wählbarer Bildfrequenz.
- **Bedienung ohne Maus und Bewegung:** Ein angeklicktes Rad lässt sich mit ← und → verstellen. VoiceOver kann die Räder bedienen. „Bewegung reduzieren“ aus den macOS-Einstellungen wird beachtet.

## Aufbau

| Teil | Ordner | Aufgabe |
| --- | --- | --- |
| `LumixPTP` | `Packages/LumixPTP` | PTP-Protokoll und Panasonic-Befehle über ImageCaptureCore, mit Unit-Tests |
| `lumix-probe` | `Packages/LumixPTP/Sources/lumix-probe` | Test- und Diagnosetool für die Kommandozeile |
| `LumixCam.app` | `LumixCam` | Vorschau, Räder, Einstellungen; liefert Bilder an die virtuelle Kamera |
| Camera Extension | `LumixCameraExtension` | CoreMediaIO-Kameras „LUMIX GH7 …“ (eine pro Seitenverhältnis), ersetzt das alte DAL-Plugin |

Die Panasonic-Befehlscodes stammen aus libgphoto2 (`camlibs/ptp2`). Der Code hier ist eigenständig.
Der Verschlusswinkel (Property `0x02000034`, Hundertstel Grad) wurde direkt an der GH7 ermittelt.

## Einrichtung

1. Xcode muss installiert sein. Entweder dauerhaft umstellen:
   ```bash
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   ```
   oder vor jedem Befehl `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` setzen.
2. Projekt erzeugen (nach Änderungen an `project.yml` erneut):
   ```bash
   xcodegen generate
   ```
3. Kamera: **Menü → Setup → USB-Modus → PC(Tether)**, dann per USB-C anschließen.
   Öffnet sich „Fotos“ oder „Digitale Bilder“, das Fenster schließen. Andere Apps, die die Kamera
   gleichzeitig nutzen (z. B. Dragonframe, LUMIX Tether), können sie einfrieren lassen.

## App bauen und starten

```bash
xcodebuild -project LumixCam.xcodeproj -scheme LumixCam -configuration Debug -derivedDataPath build build
```

Alternativ `LumixCam.xcodeproj` in Xcode öffnen und ▶︎ drücken. Vorschau und Steuerung funktionieren auch ohne
installierte virtuelle Kamera.

Mit dem Startargument `-designPreview` zeigt die App nur die Räder mit Beispielwerten, ohne Kamera:
```bash
open -n build/Build/Products/Debug/LumixCam.app --args -designPreview
```

## Virtuelle Kamera aktivieren

macOS lädt eine Camera Extension nur mit Signierung durch ein **bezahltes Apple-Developer-Team**.
Das kostenlose „Personal Team“ reicht dafür nicht; Xcode meldet dann einen Provisioning-Fehler.

1. Xcode → Einstellungen → Accounts: Das bezahlte Team muss in der Liste stehen. Seine Team-ID in
   `project.yml` bei `DEVELOPMENT_TEAM` eintragen und `xcodegen generate` ausführen.
2. Mit Signierung bauen (ohne `CODE_SIGNING_ALLOWED=NO`) und `LumixCam.app` **nach /Programme kopieren**.
3. Die App von dort starten, **Virtuelle Kamera → Installieren** klicken und unter
   *Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Kameraerweiterungen* erlauben.
4. In FaceTime, Zoom usw. die Kamera **„LUMIX GH7 …“** mit dem in der App gewählten Seitenverhältnis wählen (z. B. „LUMIX GH7 16:9“). Ohne Bilder aus der App, etwa weil sie nicht läuft
   oder Live View aus ist, zeigt die virtuelle Kamera nach 1 s ein Platzhalterbild.

### Update / Neuinstallation

**Ab Version 1.3.1 aktualisiert die App die Erweiterung beim Start selbst:** Sie fragt macOS einmal pro
Start, welche Version der Erweiterung installiert ist (`OSSystemExtensionRequest.propertiesRequest`). Ist eine
installierte, nicht entfernte Version älter (Build-Nummer `CFBundleVersion`) als die in der App enthaltene, stellt
sie dieselbe Aktivierungsanfrage wie „Installieren“; macOS ersetzt die alte Erweiterung. Im Status und Log steht
z. B. „Virtuelle Kamera wird aktualisiert (1.1 → 1.3.1) …“, danach „aktualisiert“, „Neustart nötig“ oder die
Fehlermeldung. Will macOS eine Freigabe, steht der Hinweis auf *Systemeinstellungen → Allgemein → Anmeldeobjekte &
Erweiterungen → Kameraerweiterungen* da – dort „LUMIX GH7 Kamera“ erlauben.

- **Nicht automatisch:** die Erstinstallation (nie installiert) und eine vom Benutzer entfernte Erweiterung
  („Entfernen“, auch solange sie bis zum Neustart „waiting to uninstall“ ist). Dafür „Installieren“ klicken.
- **Laufende Videocalls:** Beim Ersetzen beendet macOS die alte Erweiterung. Eine gerade in Zoom/Discord/FaceTime
  genutzte LUMIX-Kamera bricht dabei kurz ab bzw. verschwindet; danach die Kamera in der App neu auswählen.
  Die App meldet das im Status, bevor sie die Anfrage stellt. Wer das vermeiden will, startet die neue App-Version
  nicht während eines Calls.
- Solange die neue Version auf Freigabe wartet, ist **keine** LUMIX-Kamera aktiv (die alte ist schon abgemeldet) –
  in Videocall-Apps erscheint sie dann erst nach der Freigabe (ggf. App neu starten).

Manuell geht es weiterhin: „Installieren“ (ersetzt eine ältere Version) oder „Entfernen“, dann „Installieren“.
Nach Änderungen an der Erweiterung muss die Build-Nummer (`CURRENT_PROJECT_VERSION`) steigen, sonst sieht die
App keinen Grund zur Aktualisierung.
**Das gilt auch für das Update mit den wählbaren Seitenverhältnissen:** Die alte Erweiterung kennt nur 16:9 und 4:3
und nicht den Steuerkanal zur App. Ebenso für Version 1.2 (zwei eigene Kameras A/B): Die Erweiterung 1.1 kennt nur eine Kamera „Eigenes“. Version 1.3 benennt A/B in „Preset A“/„Preset B“ um; die Erweiterung erzeugt die Namen, also auch hier neu installieren, sonst heißen die Kameras weiter „Eigenes A/B“ (funktionieren aber).
Nach der Neuinstallation die Kamera in den Videocall-Apps neu auswählen.

## Prüfen

```bash
swift test --package-path Packages/LumixPTP
```

Diagnose mit `lumix-probe` (die App vorher beenden, es darf nur eine App mit der Kamera verbunden sein):

| Aufruf | Zweck |
| --- | --- |
| `swift run --package-path Packages/LumixPTP lumix-probe ~/Desktop/frames 30` | 30 Live-View-Frames speichern, Einstellungen und fps ausgeben |
| `LUMIX_SIZE=640x480 swift run … lumix-probe` | wie oben, mit gewünschter Live-View-Größe |
| `LUMIX_SIZECHANGE=1 swift run … lumix-probe` | Größe bei laufendem Bild mehrfach wechseln |
| `LUMIX_PROPS=1 swift run … lumix-probe` | rohe Antworten der Belichtungs- und Modus-Properties |
| `LUMIX_WBTEST=1 swift run … lumix-probe` | Farbtemperatur testweise setzen und zurückstellen |

## Fehlersuche

| Problem | Lösung |
| --- | --- |
| „Keine Lumix-Kamera gefunden“ | USB-Modus PC(Tether)? Anderes Kabel oder anderen Port probieren. Fotos, Digitale Bilder und Dragonframe schließen. |
| Status orange, Bild eingefroren | „Neu verbinden“. Hilft das nicht, ist meist die Kamera selbst hängen geblieben: aus- und einschalten. |
| Rad grau mit Hinweis | Die Kamera lässt den Wert im aktuellen Modus nicht zu. Belichtungsmodus wechseln (Foto: Modus-Rad, Video: Menü Kreativ-Video). |
| Wert springt zurück, orangener Hinweis | Die Kamera hat den Wert abgelehnt (z. B. außerhalb des erlaubten Bereichs). |
| „LUMIX GH7 …“ fehlt in Apps | Erweiterung installiert und erlaubt? App in /Programme? Videocall-App nach der Freigabe neu starten. Es erscheinen die Kamera der gewählten Voreinstellung sowie „Preset A“ und „Preset B“. |
| Logs der Erweiterung | `log stream --predicate 'subsystem == "com.lumixcam.LumixCam.CameraExtension"'` |
