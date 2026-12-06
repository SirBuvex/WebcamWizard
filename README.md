# WebcamWizard

Ersatz für die Panasonic „LUMIX Webcam Software (Beta)“, die ab macOS 14.1 nicht mehr läuft.
WebcamWizard (bis Version 1.5 „LumixCam“) holt das Live-Bild einer **Lumix GH7** über USB (Modus **PC(Tether)**)
oder einer **normalen Webcam**, zeigt es an, stellt es als Webcam **„WebcamWizard …“** für Zoom, Teams, FaceTime, OBS usw.
bereit, kann das Bild per **Freeze** anhalten (Standbild oder kurze Schleife) und steuert die Belichtung der Lumix vom Mac aus.

## Bedienung (ab 1.7)

- **Hauptfenster:** Oben die **Toolbar** mit Quelle (Lumix/Webcams, „Lumix neu verbinden“), Status-Pille
  („Sendet: LIVE“ grün, „FREEZE“ orange, „+ n Effekte“ pink), Format-Menü (Kameraformat für
  neu geöffnete Kameras, Füllen/Ganzes Bild), Passe-partout an/aus mit eigenem Menü fürs Passe-partout-Format (live,
  „Eigenes Verhältnis bearbeiten …“), Freeze/Live,
  Effekte-Menü und Belichtung (Popover mit den Rädern; bei einer Webcam deren Regler). Links die **Vorschau** mit
  Fußleiste (Status, Ausrichten + Optionen, Freeze), darunter die waagerechte **Galerie-Leiste** (Klick sendet, die
  ersten neun tragen die Nummern für ⌃⌘1–⌃⌘9) und optional das **Protokoll** (Darstellung › Protokoll, Standard aus;
  Wiederholungen werden als „… ×12“ zusammengefasst). Ein Hinweis oben erscheint nur bei einem Problem (virtuelle
  Kamera nicht aktiv → „Einstellungen …“).
- **Seitenleiste rechts:** fester **Live-Kopf** (Status, Freeze/Live mit Kürzel, Format, Passe-partout, Effekt-Knöpfe
  mit „n aktiv“ und „Alle aus“), darunter die Tabs **Kamera** (Lumix: Belichtungsräder, Korrektur, Weißabgleich,
  Live View, Fokus & Anzeige, Fokusmodus; Webcam: deren Regler), **Bild** (Bildstil, Ausgabeprofil, Bildanpassung,
  LUT), **Passe-partout** (ab 1.7.5: an/aus, Format, eigenes Verhältnis mit ⏎, Balkenfarbe, Übergang „Balken einblenden“ mit Dauer und „Testen“), **Freeze** (Art,
  Schleife mit „Feintuning der Schleife“, Übergänge „Freeze → Live“ und „Galerie → Stream“, Ausrichthilfe,
  „Im Finder zeigen“) und **Effekte** (alle Effekte mit Stärke, Häufigkeit,
  „Schwankend“, Gruppe „Schlechte Verbindung“ mit „Jetzt auslösen“).
- **Schwebende Steuerung (HUD) und Menüleiste:** Das HUD liegt über allen Fenstern und Spaces, auch neben
  Videocall-Apps im Vollbild, aktiviert die App beim Klicken nicht und merkt sich seine Position; es bleibt immer ganz auf einem vorhandenen Bildschirm (nach
  Monitorwechsel oder Größenänderung wird es zurückgeholt). Es zeigt Status,
  Freeze/Live, eine kompakte Galerie (Klick sendet), Effekt-Knöpfe und Ausrichten. Dieselben Bedienelemente gibt es
  im Menüleisten-Symbol (orange bei Freeze, pink bei Effekten) mit „Schwebende Steuerung zeigen/ausblenden“,
  „Schwebende Steuerung zurücksetzen“ (wieder oben rechts), „WebcamWizard öffnen“, „Einstellungen …“ und „Beenden“. Das HUD hat bewusst **kein Tastenkürzel** (⇧⌘H öffnete
  in Discord die Hilfe); geöffnet wird es über das Menüleisten-Symbol oder ohne Kürzel im Menü „Steuerung“.
  Während eines Freeze sind Vorschau-Rahmen, Hinweis „FREEZE“ und das gesendete Galeriebild orange umrandet. Optional zeigt das Dock-Symbol „FREEZE“ / „FX n“.
- **Einstellungen (⌘,):** Tabs **Quelle** (Lumix-Status, Neu verbinden, Live-View-Größe, Webcam-Status und
  -Auflösung, Spiegeln), **Ausgabe** (Kameraformat, Füllen/Ganzes Bild, Eigene Kamera A/B,
  welche Kamera im Call zu wählen ist, „Außerdem in Benutzung“; Passe-partout-Verhältnis und Balkenfarbe ab 1.7.5 im
  Seitenleisten-Tab „Passe-partout“, hier nur ein Verweis),
  **Virtuelle Kamera** (Status, Installieren, Entfernen) und **Erscheinungsbild** (Hell/Dunkel, Verschluss-Anzeige,
  HUD beim Start, Dock-Status, Entwickler: Glas-Tuning-Menü).
- **Tour „Funktionen vorstellen“ (ab 1.7.2):** Sechs Seiten (Willkommen, Formate und Passe-partout, Freeze und
  Galerie, Effekte, Steuerung im Call, Einrichtung mit Status der virtuellen Kamera) in einem eigenen, nicht modalen
  Fenster. Erscheint beim ersten Start und einmal nach Updates mit neuer Hauptfunktion (Schlüssel
  `onboardingSeenVersion`), sonst über **Hilfe › Funktionen vorstellen …**. ←/→ blättern, ↩ weiter, Esc schließt;
  „Nach Updates nicht mehr zeigen“ schaltet das automatische Öffnen ab. Konzept und Texte:
  `docs/onboarding-konzept.md`, Renderings `docs/splash-*.png`.

### Tastenkürzel

Alle Kürzel stehen in den Menüs „Steuerung“, „Effekte“ und „Darstellung“.

| Aktion | Kürzel |
| --- | --- |
| Freeze / Zurück zu Live | ⇧⌘F |
| Passe-partout an/aus | ⌥⌘P |
| Passe-partout-Format weiter / zurück | ⌥⌘→ / ⌥⌘← |
| Galerie-Freeze 1–9 senden | ⌃⌘1 … ⌃⌘9 |
| Ausrichthilfe (nur während eines Freeze) | ⌥⌘A |
| Protokoll ein/aus | ⌥⌘L |
| Seitenleiste: Kamera / Bild / Passe-partout / Freeze / Effekte | ⌘1 / ⌘2 / ⌘3 / ⌘4 / ⌘5 |
| Effekt an/aus: Glitch, VHS / Rauschen, Hänger, Schlechte Auflösung, Extremer FPS-Drop, Fehlender Keyframe, Niedrige Bitrate | ⌥⌘1 … ⌥⌘7 |
| Alle Effekte aus (bricht auch laufende Ausbrüche ab) | ⌥⌘0 |
| Ausbruch „Schlechte Verbindung“ jetzt auslösen (in Menü-Reihenfolge; der 10. „Bitrate-Einbruch“ auf 0) | ⌃⌥⌘1 … ⌃⌥⌘9, ⌃⌥⌘0 |
| Einstellungen | ⌘, |
| Glas-Tuning (nur Entwicklermodus oder `-designPreview`) | ⌥⌘G, im Panel ⇧⌘C |

### Begriffe

| Begriff | Bedeutung |
| --- | --- |
| Freeze | Das gesendete Bild wird angehalten (Standbild oder kurze Schleife), live läuft im Hintergrund weiter. |
| Galerie-Freeze | Ein gespeicherter Freeze aus der Galerie, der erneut gesendet wird. |
| Passe-partout | Balken in der Balkenfarbe, die im Kamerabild ein Fenster in einem anderen Seitenverhältnis freilassen; wirkt live. |
| Kameraformat | Seitenverhältnis und Größe der virtuellen Kamera; gilt für neu geöffnete Kameras. |
| Eigene Kamera A/B | Zwei frei einstellbare Kameraformate. Im Call heißen sie „WebcamWizard Preset A (…)“ bzw. „… Preset B (…)“. |
| Hänger | Dauereffekt: das Bild bleibt ab und zu kurz hängen (früher „Einfrieren-Fake“). |
| Ausbruch | Einmaliger Effekt der Gruppe „Schlechte Verbindung“: Hänger, Artefakte, dann sauber zurück. |
| Dauereffekt | Effekt, der bis zum Ausschalten wirkt (Glitch, VHS, Hänger, Schlechte Auflösung, Extremer FPS-Drop, Fehlender Keyframe, Niedrige Bitrate). |
| Ausrichthilfe | Nur in der Vorschau: Live-Bild mit dem Freeze darüber, um sich vor „Zurück zu Live“ auszurichten. |
| Fokusmodus | AFS / AFC / AFF / MF der Lumix. |
| AF-Modus | Wo die Kamera scharfstellt: Verfolgung, gesamtes Feld, Zone, 1-Feld oder Punkt. |
| Fokusfeld | Position des Fokusfelds; bei 1-Feld und Zone per Klick in die Vorschau. |
| Autofokus | Einmal scharfstellen („Autofokus auslösen“). |
| HUD | Schwebende Steuerung über allen Fenstern (über das Menüleisten-Symbol). |

## Funktionen

- **Quelle** (ab 1.6): im Quelle-Menü der Toolbar „Lumix (USB, PC-Tether)“ oder eine angeschlossene Webcam
  (eingebaute Kamera, USB-Webcams, Continuity-Kamera, Schreibtischansicht). Die eigenen virtuellen Kameras
  „WebcamWizard …“ erscheinen nicht in der Liste (erkannt an Geräte-ID, Modell „LumixCam Virtual Camera“, Hersteller und Name, auch dem alten „LUMIX GH7 …“).
  Seitenverhältnisse, Eigene Kamera A/B, Passe-partout mit Übergängen, LUT und Bildregler, Spiegeln und Freeze gelten für
  jede Quelle. Belichtungsräder, Fokus, Zebras/Peaking, Bildstil und Rec.709-Umwandlung gibt es nur für die Lumix.
  Ist eine Webcam die Quelle, bleibt die Lumix verbunden, ihr Live View ist aber aus. Die Wahl wird gespeichert;
  eine getrennte Webcam startet wieder, sobald sie angeschlossen wird.
  - **Webcam-Auflösung:** Liste der Größen der Webcam (höchstens 30 fps); Standard ist die größte bis 1920×1080
    mit mindestens 25 fps. Die Wahl wird je Webcam gespeichert.
  - **Webcam-Einstellungen:** nur, was macOS öffentlich anbietet und die Webcam unterstützt: Fokus, Belichtung
    und Weißabgleich jeweils Automatisch / Einmal / Fixiert, Fokus-/Messpunkt per Klick in die Vorschau, Licht
    (falls vorhanden), Folgemodus (Center Stage, systemweit) und ein Knopf für das Videoeffekte-Menü von macOS
    (Porträt, Studiolicht usw. kann nur der Nutzer dort schalten). Manuelle Belichtungszeit, ISO, Kelvin,
    Fokusentfernung und Zoom sind in AVFoundation unter macOS nicht verfügbar (`API_UNAVAILABLE(macos)`).
    UVC-Steuerung direkt über IOKit/USB ist bewusst nicht eingebaut: Seit macOS 12.3 gehört die Webcam dem
    UVC-Treiber des Systems, die Zuordnung AVCaptureDevice ↔ USB-Gerät und die Einheiten-IDs müssten je Kamera aus
    den Deskriptoren gelesen werden, und für eingebaute bzw. Continuity-Kameras gibt es gar keinen USB-Weg. Das wäre
    ohne viele Testkameras nicht robust. Bietet eine Webcam nichts an, wird sie nur als Quelle genutzt; Helligkeit,
    Kontrast und Farbe lassen sich dann im Tab „Bild“ einstellen.
- **Freeze** (ab 1.6): Der Knopf **Freeze** (Toolbar, Live-Kopf, Vorschau-Fußleiste, HUD, Menü „Steuerung“, ⇧⌘F)
  hält das Bild der virtuellen Kamera an, z. B. für eine Pause, in der man trotzdem im Bild zu sitzen scheint.
  - **Standbild** oder **Kurze Schleife**: Die letzten 1–10 s (einstellbar) laufen vorwärts und dann rückwärts
    (Ping-Pong), dadurch gibt es keinen Sprung.
  - **Wendepunkte der Schleife** (ab 1.6.7): „Hin und zurück“ oder „Nur vorwärts“ (am Ende halten, dann von vorn;
    der Sprung zum Anfang wird 0,3 s überblendet, damit er nicht wie ein harter Schnitt wirkt). **Halten** 0–2 s an
    jedem Wendepunkt, **Abbremsen** 0–100 % (0 = wie bisher; sonst weiche Geschwindigkeitsrampe bis 0,9 s, höchstens
    45 % der Schleife, Zwischenbilder werden überblendet). Gilt auch für Schleifen aus der Galerie.
  - Gespeichert wird immer das **unbeschnittene Quellbild** vor LUT, Bildreglern, Zuschnitt und Passe-partout, in der
    Live-Auflösung der Quelle (Lumix: die gewählte Live-View-Größe, für die beste Qualität die größte wählen;
    Webcam: die gewählte Auflösung, Schleifen höchstens 1280 Pixel lang). Seitenverhältnis, Passe-partout mit
    Übergängen, Spiegeln, LUT und Bildregler wirken live auch auf einen Freeze und lassen sich währenddessen ändern.
  - Während Freeze: oranger Rahmen und Hinweis „FREEZE – … wird gesendet“ in der Vorschau, oben rechts klein das
    echte Live-Bild („Live (nicht gesendet)“). Klicks in die Vorschau setzen dann keinen Fokus.
  - **Ausrichthilfe** (ab 1.6.9, nur in der App-Vorschau, nie im Stream): Damit der Übergang zurück zu Live nicht
    auffällt, zeigt die große Vorschau während eines Freeze das **Live-Bild mit dem Freeze darüber** – man bringt sich
    wieder in dieselbe Position und geht dann live. Einschalten mit dem Knopf **Ausrichten** neben Freeze, im Menü
    „Steuerung“ oder mit **⌥⌘A** (nur während eines Freeze); Option „Automatisch an, solange ein Freeze aktiv ist“
    (nicht beim „Übergang testen“). Darstellung: **Halbtransparent** (Deckkraft 10–90 %), **Differenz** (je schwärzer,
    desto deckungsgleicher) oder **Konturen** (Kanten des Freeze cyan über dem abgedunkelten Live-Bild), siehe
    `docs/ausrichthilfe.png`. Unten links zeigt ein Balken die **Deckung** in Prozent (grob gemessen,
    Helligkeitsänderungen werden herausgerechnet; grün ab 85 %). Während der Ausrichthilfe: cyanfarbener Rahmen und Hinweis
    „AUSRICHTEN – Stream zeigt weiter den Freeze“ (bewusst anders als das Orange des Freeze), oben rechts klein, was
    wirklich gesendet wird („Gesendet (Freeze)“, orange umrandet).
    Geometrie wie die Ausgabe (Format, Zuschnitt, Passe-partout, Spiegeln); LUT und Bildregler wirken auf beide Bilder,
    Dauereffekte nur auf den gesendeten Freeze. **Bezugsbild bei Schleifen:** „Gesendetes Bild“ (Standard – genau von
    diesem Bild startet der Übergang zurück zu Live; es bewegt sich allerdings mit der Schleife), „Letztes Bild“ (bei
    einer frischen Schleife der Moment des Freeze-Drucks, steht still) oder „Erstes Bild“. Berechnet mit Core Image in
    Vorschaugröße auf den Live-Bildern der Quelle (Lumix oder Webcam); der Stream läuft unabhängig davon im Freeze-Takt.
  - **Übergänge:** Ein gerade aufgenommener Freeze wechselt sofort ohne Übergang. „Freeze → Live“ und
    „Galerie → Stream“ (ab 1.6.7, gilt für die ganze Galerie; Tab „Freeze“) sind getrennt einstellbar, je mit Dauer
    0,1–3 s; beim ersten Start wird der bisherige gemeinsame Wert für beide übernommen. Auswahl u. a. Überblenden,
    Über Schwarz, Wischen, Zoom-Durchflug, Wirbel, Pixel, Glitch, Lichtblitz, Kacheln, VHS-Rücklauf und
    **Schlechter Empfang** (Bild stockt und springt, zerfällt in Makroblöcke, dann sauber das neue Bild).
    Gruppe **Schlechte Verbindung** (ab 1.6.8, nach echten Videocall-Artefakten; jeder beginnt mit einem kurzen
    Hänger und endet sauber im neuen Bild; ein gemeinsamer Regler „Stärke“ von subtil bis übertrieben):
    **Framedrops** (stockende, sich fangende Bildrate), **Neuaufbau zeilenweise**, **Neuaufbau in Blöcken**,
    **Unscharf, dann schärfer** (niedrige Auflösung, stufenweise scharf), **Datamosh**
    (Bewegung verschmiert das alte Bild bis zum Keyframe), **Teilbereiche eingefroren** und (ab 1.6.12)
    **Netz erholt sich**. Kontaktbögen unter `docs/freeze-fx-*.png`.
    Ab 1.6.12 realistischer nach `docs/verbindung-design.md` (Recherche zu Zoom, Teams, Discord und WebRTC):
    **Neuaufbau in Blöcken** zeigt nach dem Hänger den Keyframe Slice für Slice – Läufe von Makroblöcken auf dem
    16-Zeilen-Raster der Sendestufe, grob von oben nach unten, einzelne Slices kommen verspätet, der Rest bleibt
    eingefroren (keine bunten Blöcke mehr). Das neue Bild ist dabei klein und echt JPEG-komprimiert und wird in ein
    bis zwei Stufen scharf. **Netz erholt sich**: Hänger, Keyframe in niedriger Stufe (oft als Slices), Qualität
    steigt, dann sichtbare Auflösungssprünge bis zur vollen Schärfe; am besten mit 2–3 s Dauer. Ab 1.7.4 beim
    Zurück zu Live mit **Vorlauf** (Regler „Vorlauf“, 0–8 s, Standard 3 s, gespeichert unter
    `freezeRecoveryPreroll`): erst bricht das Netz im laufenden Freeze ein (Drops, Hänger, Stufen herunter bis
    unscharf), dann die Erholung ins Livebild. Läuft gerade ein Ausbruch „Kurzer Einbruch“ (⌃⌥⌘7), entfällt
    der Vorlauf: die Erholung startet auf dessen Stufe und beendet ihn, das
    Livebild ist danach sauber. Zeitleiste mit und ohne Effekt: `docs/netz-erholt-vorlauf.png`. Jeder Übergang
    der Gruppe läuft jedes Mal anders (Zufalls-Seed: Tempo ±25 %, Länge des Hängers, Stufen, Slices, Anzahl
    Streifen/Bereiche). Kontaktbögen: `docs/neuaufbau-bloecke-neu.png`, `docs/erholung-uebergang.png`,
    `docs/verbindung-varianten.png`.
- **Effekte** (ab 1.6.7, Tab „Effekte“, Live-Kopf, HUD und Menü „Effekte“): Dauereffekte auf dem gesendeten
  Bild – **Glitch** (⌥⌘1), **VHS / Rauschen** (⌥⌘2), **Hänger** (⌥⌘3, das Bild hängt zufällig kurz),
  **Schlechte Auflösung** (⌥⌘4), **Extremer FPS-Drop** (⌥⌘5), **Fehlender Keyframe** (⌥⌘6), **Niedrige Bitrate**
  (⌥⌘7); ⌥⌘0 schaltet alle aus. Je Effekt Stärke und Häufigkeit (selten ≈ alle 25 s, oft ≈ alle
  1–2 s). Sie wirken vor dem Passe-partout (die Balken bleiben sauber), für jede Quelle und auch während eines
  Freeze. Beim Start der App sind alle aus (nur Stärke/Häufigkeit werden gespeichert). Solange einer an ist, zeigt die
  Vorschau oben links einen pinken Hinweis „EFFEKT AKTIV: …“.
  - **Schlechte Verbindung** (ab 1.6.10, Gruppe im Tab „Effekte“): die sechs Übergänge der
    gleichnamigen Freeze-Gruppe als **Ausbrüche** – Hänger auf dem aktuellen Bild, dann die Artefakte, dann sauber
    zurück auf Live. Eingeschaltet kommen sie in zufälligen Abständen (Häufigkeit); zusätzlich löst der Blitz-Knopf
    bzw. das Kürzel sofort einen einzelnen Ausbruch aus, auch wenn der Effekt nicht an ist: **Framedrops** (⌃⌥⌘1),
    **Neuaufbau zeilenweise** (⌃⌥⌘2), **Neuaufbau in Blöcken** (⌃⌥⌘3), **Unscharf, dann schärfer** (⌃⌥⌘4),
    **Datamosh** (⌃⌥⌘5), **Teilbereiche eingefroren** (⌃⌥⌘6), **Kurzer Einbruch** (⌃⌥⌘7, ab 1.6.12; bis 1.7.5 „Verbindung bricht ein“),
    **Kurzer FPS-Drop** (⌃⌥⌘8, ab 1.7.8), **Kurz kein Keyframe** (⌃⌥⌘9, ab 1.7.8). Die
    Stärke bestimmt Heftigkeit und Länge eines Ausbruchs (0,6 s bei 0 % bis 2,5 s bei 100 %). ⌥⌘0 bricht laufende
    Ausbrüche sofort ab.
  - **Kurzer Einbruch** (ab 1.6.12, ⌃⌥⌘7 löst aus; bis 1.7.5 hieß der Ausbruch „Verbindung bricht ein“): ein ganzer Einbruch wie im echten Call – 3–6 kurze
    Framedrops (2–5 Bilder) in unregelmäßigem Rhythmus, kurz stockende Bildrate, ein langer Hänger (20–45 Bilder),
    dann kommt das Bild eine oder zwei Stufen kleiner (oft Slice für Slice) und fällt in harten Stufen weiter bis
    etwa 360p (Stärke 0 %) bzw. 144p (100 %), mit vereinzelten Hängern; es bleibt eine Weile schlecht
    (Qualität pumpt) und erholt sich in Stufen. Dauer etwa 10–18 s, jedes Mal anders (Anzahl und Länge der
    Drops, Hänger, Stufenfolge, Tempo). Kontaktbögen: `docs/verbindung-bricht-ein.png`, `docs/verbindung-varianten.png`.
  - **Verbindung bricht ein** als Dauereffekt (1.7.4–1.7.14, ersetzte „Schlechter Empfang“) ist nach 1.7.14
    **entfernt**: „Niedrige Bitrate“ deckt ihn ab. Die übrigen Dauereffekte sind seitdem eins nach vorn gerückt
    (Glitch ⌥⌘1 … Niedrige Bitrate ⌥⌘7). Seine gespeicherten Stärke-/Häufigkeit-Werte
    (`liveEffect.connPermanent.*`) werden ignoriert. Ausbruch „Kurzer Einbruch“ (⌃⌥⌘7) und „Netz erholt sich“
    mit Vorlauf bleiben.
  - **Schlechte Auflösung** (⌥⌘4, ab 1.6.10): dauernd so, als hätte der Call die Auflösung heruntergeregelt;
    Stärke ≈ 720p (0 %) bis ≈ 144p (100 %), ab 40 % mit 20 fps, ab 75 % mit 15 fps. Ab 1.6.12 mit **echter
    JPEG-Kompression**: das verkleinerte Bild wird je Frame mit der Qualität der Stufe kodiert (ImageIO über
    `CIContext.jpegRepresentation`, 720p ≈ 0,6 … 144p ≈ 0,1), leicht entblockt wie H.264 und bilinear
    hochskaliert – Blöcke in flachen Flächen, Ringe an Kanten, Farbbluten, Stufen in Verläufen, wachsige Haut.
    Die Qualität flackert leicht und pumpt alle 1–3 s kurz, alle 3–6 s ein Hänger von 2–3 Bildern. Gemessen
    (1080p, M-Mac): 2–9 ms pro Bild. **Einschalten:** erst bricht die Verbindung ein (Drops, Hänger, Stufen
    herunter), dann bleibt die gewählte Auflösung. **Ausschalten:** das Bild erholt sich in Stufen (Qualität
    steigt, Auflösungssprünge im Abstand von 0,6–1 s, etwa 3–4 s). **⌥⌘0 „Alle aus“ schaltet dagegen sofort
    sauber** – es ist der Notschalter, wenn das Bild augenblicklich gut sein muss. Option **Schwankend**: die
    Auflösung wechselt in Stufen wie bei einer adaptiven Bitrate (plötzlich schlechter, langsam wieder besser),
    Häufigkeit-Regler. Kontaktbögen: `docs/schlechte-aufloesung-jpeg.png`, `docs/aufloesung-einschalten.png`,
    `docs/erholung-ausschalten.png`.
    **Ab 1.7.13** läuft der eingeschwungene Zustand (nach dem Einbruch) statt mit JPEG je Bild auf der
    Encoder-Emulation von „Niedrige Bitrate“ (`LowBitrateCodec`): feste Arbeitshöhe der Stufe, Bitrate dazu
    ≈ 800 kbit/s · (Höhe/720)^1,6 (720p ≈ 800, 360p ≈ 260, 144p ≈ 60 kbit/s; Stärke senkt sie um bis zu 20 %, die
    Pumpen auf 55 %, bei 20/15 fps bekommen die Bilder die Bits von 30 fps). Damit Schlieren hinter Bewegungen,
    stehenbleibende Flächen und Keyframe-Pumpen statt von Bild zu Bild flimmernder JPEG-Blöcke; ein Stufenwechsel
    (schwankend) ist ein Keyframe. Stufen, Bildrate, Hänger, Einbruch beim Einschalten und Erholung beim
    Ausschalten (beide weiter über `CallStream`/JPEG), Stärke, Häufigkeit und Schlüssel bleiben; ⌥⌘0 sofort sauber.
    Gemessen (1080p, eingeschwungen): 0 % Mittel 11,1 / p95 14,4 ms, 50 % 8,6 / 11,0 ms, 85 % 7,5 / 8,8 ms
    (vorher 9,9 / 14,3, 5,9 / 8,0, 6,6 / 8,6 ms). Vorher/nachher: `docs/aufloesung-bitrate.png`.
    Kontaktbögen unter `docs/effekt-*.png`.
  - **Extremer FPS-Drop** (⌥⌘5, ab 1.7.8; Ausbruch **Kurzer FPS-Drop** ⌃⌥⌘8): dauernd nur wenige Bilder pro
    Sekunde, unregelmäßig (Stärke: ≈ 15 fps bei 0 % bis ≈ 3 fps bei 100 %, ab und zu fällt ein Bild aus), dazu
    zufällig längere Pausen mit Standbild (Häufigkeit: selten ≈ alle 20 s, oft ≈ alle 2 s; Länge 0,6–3 s je nach
    Stärke). Die Auflösung bleibt voll. Der Ausbruch (2–6 s) beginnt mit einer Pause, läuft mit niedriger Bildrate
    (eventuell noch eine Pause) und fängt sich im letzten Viertel. Gemessen (1080p): neue Bilder ≈ 1 ms (Kopie),
    gehaltene ≈ 0 ms. Kontaktbogen mit Zeitleiste: `docs/effekt-fps-drop.png`.
  - **Fehlender Keyframe** (⌥⌘6, ab 1.7.8; Ausbruch **Kurz kein Keyframe** ⌃⌥⌘9; ab 1.7.10 überarbeitet): es fehlt
    nur der Keyframe, alles andere läuft weiter. Die P-Frames wenden Bewegung (je Makroblock) und Änderungen des
    Livebilds fortlaufend auf eine falsche Referenz an – grau (wie ein Decoder ohne Referenz) oder ein 2–4 s altes
    Bild: das Bild lebt mit, aber auf falscher Basis (graue und verschmierte Flächen, Geisterkanten, wo sich etwas
    bewegt). Kein Hänger, keine zusätzlichen Störungen, keine nach und nach einlaufenden richtigen Blöcke; mit dem
    nächsten ankommenden Keyframe ist das Bild schlagartig sauber.
    - **Dauereffekt (⌥⌘6):** solange er an ist, wird jeder Keyframe übersprungen, der Fehler baut sich durchgehend
      weiter auf. Ausschalten: der nächste Keyframe kommt, sofort sauber (⌥⌘0 ebenso). Stärke: wie stark die
      Bewegung das falsche Bild verschiebt (wirkt live); kein Häufigkeit-Regler mehr.
    - **Ausbruch (⌃⌥⌘9):** Einstellung **Übersprungene Keyframes** (1–5, Standard 1; gespeichert unter
      `liveEffect.connMissingKeyframe.skippedKeyframes`). Das Bild bleibt n Keyframe-Abstände auf falscher Referenz
      und wird beim (n+1)-ten Keyframe sauber. Der Abstand kommt aus der Stärke (≈ 0,8 s bei 0 % bis 3,5 s bei
      100 %, ±10 %); die Zeile zeigt die ungefähre Dauer. Häufigkeit wie bei den anderen Ausbrüchen.
    Jedes Mal anders (Zufalls-Seed). Gemessen (1080p): während des Effekts Mittel ≈ 11 ms, p95 ≈ 15 ms, max
    ≈ 21–46 ms (erstes Bild). Kontaktbogen (1 und 3 übersprungene Keyframes, Dauereffekt über 20 s):
    `docs/effekt-fehlender-keyframe.png`.
  - **Datamosh-Stil** (ab 1.7.8, ab 1.7.11 auf einer **Codec-Emulation**; im Tab „Effekte“ unter dem Ausbruch
    „Datamosh“ und im Freeze-Übergang „Datamosh“, eine Einstellung für beide). Die Codec-Emulation (`CodecMosh`,
    eigenständig nachgebaut, nur CPU/Core Image) arbeitet wie ein echter Decoder mit falscher Referenz: das Livebild
    wird auf ≤ 1024 px verkleinert, je Makroblock (16 px) sucht eine Drei-Schritt-Blocksuche den Bewegungsvektor,
    das Residuum (Livebild − bewegungskompensiertes Vorbild) wird mit Totzone quantisiert, und das Referenzbild wird
    mit den Vektoren blockweise verschoben und um das Residuum korrigiert – ausgehend vom hängenden Bild (bzw. grau
    oder alt beim fehlenden Keyframe). Stile: **Klassisch (Keyframe fehlt)**; **Delta-Frames wiederholt (Smear)** –
    jeder Delta-Frame wird mehrmals dekodiert, Regler **Wiederholungen** 1–20× (Schlüssel `datamosh.duplicates`;
    ohne ihn abgeleitet aus dem alten `datamosh.smearStrength`); **Paketverlust (Makroblöcke)** – Läufe von
    Makroblöcken mit falschen Vektoren und leichter Farbdrift, Regler **Paketverlust** (`datamosh.corrupt`);
    **Farbschlieren** wie bisher (Core Image). Für die Codec-Stile außerdem **Bitrate** (`datamosh.bitrate`;
    niedrig: grobe Korrekturen, Fehler bleiben stehen) und **Mosh-Dauer** (0,5–5 s bis zum Keyframe,
    `datamosh.smearDuration`; der Ausbruch wird so lang wie nötig, im Übergang endet es spätestens kurz vor dessen
    Ende). Die Stärke des Ausbruchs senkt zusätzlich die Bitrate. Vorbild: DatamoshLive (geikha) und Datamosh Studio,
    die echte Encoder/Decoder (WebCodecs) mit verworfenen Keyframes und wiederholten Delta-Frames nutzen; kein Code
    übernommen (GPL-3.0 bzw. ohne Lizenzangabe). „Fehlender Keyframe“ (⌥⌘6/⌃⌥⌘9) läuft ab 1.7.11 auf derselben
    Emulation. Gemessen (1080p): Klassisch Mittel 4,9 ms / p95 7,0 ms, 4× 6,2 / 8,8 ms, 20× 10,5 / 15,8 ms,
    Paketverlust 5,5 / 7,7 ms. Kontaktbogen: `docs/datamosh-live.png` (älter: `docs/datamosh-stile.png`).
    Ab 1.7.12 steht der Regler **Bitrate** oben in den Datamosh-Optionen und zeigt kbit/s (50 kbit/s … 3 Mbit/s,
    logarithmisch; gespeichert weiter als 0 … 1 unter `datamosh.bitrate`).
    **Paketverlust ab 1.7.14** (vorher lief es nach der Mosh-Dauer sauber, der Ausbruch aber noch ≈ 1 s weiter, und
    Verluste kamen nur stoßweise – das wirkte „zwischendurch wieder flüssig“): ein laufender Verlustprozess mit
    gutem/schlechtem Zustand (Gilbert–Elliott) verliert jedes Bild Pakete, in Bursts; auch im guten Zustand ab und zu
    eins. Verlorene Pakete (Makroblock-Läufe oder ganze Bildstreifen) frieren ein oder bekommen völlig falsche Vektoren
    (bis ±64 px Arbeitsauflösung), optional mit kräftigen Farbfehlern; beim Warten auf Pakete stockt das Bild (das
    übersprungene Delta fehlt dauerhaft). Fehler bleiben bis zum Keyframe; **Kaputte Keyframes**: die ersten zwei
    (je Mosh-Dauer) kommen unvollständig an, erst der dritte macht sauber. Der Ausbruch endet jetzt mit dem sauberen
    Keyframe (Länge = Mosh-Dauer · Keyframes / (0,95 − Hänger)). Optionen: **Paketverlust** (`datamosh.corrupt`, wie
    bisher; 100 % = heftig), **Verlust-Bursts** (`datamosh.lossBurst`, 0,5), **Falsche Vektoren** (`datamosh.lossVectors`,
    0,5; 0 % = eingefrorene Blockreihen), **Farbfehler** (`datamosh.lossColor`, 0,3), **Ganze Bildstreifen (Slices)**
    (`datamosh.lossSlices`, aus), **Kaputte Keyframes** (`datamosh.lossKeyframes`, an). Gemessen (1080p, Ausbruch):
    Mittel 5,6–6,5 ms, p95 8,3–9,5 ms. Kontaktbogen mit Zeitleiste: `docs/datamosh-paketverlust.png`.
  - **Niedrige Bitrate** (⌥⌘7, ab 1.7.12; Ausbruch **Bitrate-Einbruch** ⌃⌥⌘0): was ein Encoder bei zu wenig Bitrate
    macht – kein Datamosh, die Keyframes kommen. Eigene Encoder-Emulation (`LowBitrateCodec`, CPU, auf den Bausteinen
    von `CodecMosh`): Arbeitsauflösung je nach Bitrate 576 … 180 Zeilen (gewechselt an einem Keyframe), Keyframe alle
    2–3 s, dazwischen Delta-Frames mit Bewegungssuche je 16-px-Makroblock gegen das *dekodierte* Bild (geschlossene
    Schleife) und je 8×8-Block die günstigste Variante aus Überspringen / Mittelwert / vier 4×4-Mittelwerten / jedes
    Pixel (Fehler + λ · Bits). Eine Ratenregelung mit Puffer hält das Budget; ein Keyframe kostet viel, die
    Delta-Frames danach müssen sparen (Keyframe-Pumpen). Ergebnis: Makroblöcke, verwaschene Flächen, Schlieren hinter
    Bewegungen; ruhige Flächen werden von Bild zu Bild schärfer. Leicht entblockt und bilinear hochskaliert.
    - **Bitrate** (statt „Stärke“, in kbit/s): 3 Mbit/s … 50 kbit/s logarithmisch (intern Stärke 0 … 1); wirkt live
      und gleitend (Zeitkonstante 0,35 s).
    - **Schwankend** (`liveEffect.lowBitrate.fluctuating`): die Bitrate wandert zufällig (etwa ×0,5 … ×1,5) und bricht
      ab und zu kurz ein (×0,1 … ×0,3 für 0,4–1,5 s; Häufigkeit: selten ≈ alle 20 s, oft ≈ alle 2–3 s).
    - Ausschalten: die Bitrate steigt in 1,2 s auf 3 Mbit/s, dann sauber (⌥⌘0: sofort).
    - **Bitrate-Einbruch** (Ausbruch): in 0,2 s hinunter auf ≈ 400 kbit/s (0 %) … 40 kbit/s (100 %), eine Weile unten,
      dann zurück auf 3 Mbit/s; 2,5–6 s je nach Stärke. Läuft „Niedrige Bitrate“, zieht er sie weiter hinunter.
    Gemessen (1080p, ganzer Effekt-Durchlauf): 3 Mbit/s Mittel 8,4 / p95 10,4 ms, 400 kbit/s 6,4 / 8,2 ms,
    50 kbit/s 4,1 / 5,7 ms, schwankend 6,5 / 10,6 ms, Einbruch 6,3 / 9,3 ms. Kontaktbogen:
    `docs/effekt-bitrate.png`.
  - **Galerie** (Galerie-Leiste unter der Vorschau): Jeder Freeze wird automatisch mit Vorschaubild gespeichert (Name „Standbild · Datum“ bzw.
    „Schleife 3 s · Datum“). Klick sendet ihn, Rechtsklick: Senden, Umbenennen …, Auswählen, Löschen (in den Papierkorb).
    **Mehrfachauswahl** (ab 1.6.7): ⌘-Klick schaltet einen Freeze in die Auswahl, ⇧-Klick wählt einen Bereich, ⌘A alle
    (Galerie muss den Fokus haben, sonst Knopf „Alle“ der Auswahl-Leiste); Esc oder ein einfacher Klick hebt die Auswahl auf – solange
    etwas ausgewählt ist, sendet ein einfacher Klick nichts. Löschen mit Entf/⌫, dem Knopf unter der Galerie oder
    Rechtsklick „X Freezes löschen …“; ab zwei Freezes kommt eine kurze Rückfrage. Wird der gerade gesendete Freeze
    gelöscht, geht der Stream mit dem eingestellten Übergang zurück zu Live.
    Ablage: `~/Library/Application Support/com.webcamwizard.WebcamWizard/Freezes/<ID>/` mit `info.json`, `thumb.jpg` und
    den Bildern als JPEG-Folge (`0000.jpg` …). JPEG-Folge statt HEVC/MOV, weil die Ping-Pong-Schleife jedes Bild
    direkt (auch rückwärts) braucht; die Lumix-JPEGs werden unverändert übernommen.
  - **Grenzen für Speicher und CPU:** Der Ringpuffer läuft nur, wenn „Kurze Schleife“ gewählt ist, und hält höchstens
    10 s, 600 Bilder und 160 MB. Die Lumix-JPEGs werden direkt gepuffert (keine Zusatzarbeit, bei 1280×960 etwa
    50–150 kB pro Bild, also ca. 15–45 MB für 10 s bei 30 fps). Webcam-Bilder werden auf höchstens 1280 Pixel verkleinert
    und als JPEG (Qualität 0,75) auf einem eigenen Thread komprimiert; ist er noch beschäftigt, wird ein Bild
    ausgelassen. Beim Abspielen wird pro Ausgabebild ein JPEG dekodiert (wie beim Lumix-Live-Bild, wenige ms),
    die Schleife liegt nur komprimiert im Speicher. Überblendungen laufen auf der GPU (Core Image).

- **Live-Bild** mit bis zu 1280×960 bei 30 fps. Die Größe ist wählbar (640×480, 960×720, 1280×960) und lässt sich bei laufendem Bild wechseln.
- **Virtuelle Kamera mit wählbarem Seitenverhältnis** („Seitenverhältnis der virtuellen Kamera“). Für jedes Verhältnis gibt es eine eigene Kamera mit genau einem Format:

  | Kamera | Format |
  | --- | --- |
  | „WebcamWizard 16:9“ | 1920×1080 |
  | „WebcamWizard 4:3“ | 1440×1080 |
  | „WebcamWizard 1:1“ | 1080×1080 |
  | „WebcamWizard 9:16“ | 1080×1920 (hochkant) |
  | „WebcamWizard 21:9“ | 2560×1080 |
  | „WebcamWizard 3:2“ | 1620×1080 |
  | „WebcamWizard 4:5“ | 1080×1350 |
  | „WebcamWizard Preset A (W:H)“ | aus dem benutzerdefinierten Verhältnis A berechnet (z. B. „Preset A (5:4)“, 1352×1080) |
  | „WebcamWizard Preset B (W:H)“ | aus dem benutzerdefinierten Verhältnis B berechnet (z. B. „Preset B (2.35:1)“, 2538×1080) |

  - **Eigene Kamera A / B** (Kameranamen „WebcamWizard Preset A/B (…)“): Im Format-Menü, im Passe-partout-Format-Menü und in Einstellungen › Ausgabe stehen unter den festen Formaten „Eigene Kamera A“ und „Eigene Kamera B“ (mit ihrem aktuellen Verhältnis); die Eingabefelder und der Status liegen in Einstellungen › Ausgabe. Zwei frei einstellbare Verhältnisse, je mit eigenen Feldern Breite : Höhe – als Verhältnis (z. B. 5:4, 2.35:1) oder als Pixelmaße (z. B. 1280:1024, je 480–2560 Pixel, hochkant höchstens 1920 hoch). Aus einem Verhältnis wird: kurze Seite 1080, lange Seite passend, höchstens 2560 breit bzw. 1920 hoch; darüber hinaus wird die kurze Seite kleiner, aber nicht unter 480. Alle Maße sind gerade. Der Kameraname zeigt das eingegebene Verhältnis. A und B sind **immer** als Kameras vorhanden (auch wenn in der App gerade etwas anderes gewählt ist) und gleichzeitig nutzbar, z. B. A in Zoom und B in OBS; so lässt sich in der Videocall-App zwischen zwei eigenen Verhältnissen umschalten. Auch wenn A oder B einer Voreinstellung oder einander entsprechen, bleiben es eigene Kameras („Preset A (16:9)“). Die bisherige Einstellung „Eigenes“ wird zu A. Bis Version 1.2 hießen die beiden „Eigenes A“ und „Eigenes B“; Einstellungen und Kamera-IDs bleiben erhalten, nur die Namen ändern sich.
  - **Pixelmaße von A/B:** Die lange Seite weicht ggf. um 2–4 Pixel vom exakten Verhältnis ab (≤ 0,2 % bei 1080p, unsichtbar), z. B. A 16:9 = 1924×1080, B 16:9 = 1922×1080. Grund: Die Erweiterung ordnet jedes Bild über seine Pixelgröße einer Kamera zu – das ist das einzige Merkmal, das nachweislich über den CMIO-Sink ankommt. A hat immer eine gerade, B eine ungerade halbe Summe (Breite + Höhe)/2, und keine nutzt eine Voreinstellungsgröße; so sind alle Größen eindeutig, auch eine alte Größe, die noch gestreamt wird.
  - **Füllen (zuschneiden)** oder **Ganzes Bild (Ränder)** für das gewählte Format.
  - **Passe-partout** (Schalter in Live-Kopf, Toolbar und Tab „Passe-partout“, ⌥⌘P, Standard aus) mit **Passe-partout-Format** im eigenen Menü neben dem Schalter (Toolbar: eine Kapsel aus An/Aus-Knopf und Format; Live-Kopf: Schalter und Format als gemeinsamer Block) und im Tab „Passe-partout“ (feste Formate, Eigene Kamera A/B und „Eigenes …“; Standard 16:9, weiter/zurück mit ⌥⌘→/⌥⌘←): Die Kamera behält **immer** das gewählte Kameraformat und ihren Namen (z. B. „WebcamWizard 4:3“, 1440×1080); schwarze Balken lassen darin ein Fenster im Passe-partout-Format frei (z. B. 16:9 in 4:3 → Balken oben/unten; 4:3 in 16:9 → links/rechts). Für Eigene Kamera A/B gilt das eingegebene Verhältnis – ohne die Grenzen des Kameraformats. „Eigenes …“ nutzt die Felder Breite : Höhe im Tab „Passe-partout“ (bis 1.7.0 in Einstellungen › Ausgabe; „Eigenes Verhältnis bearbeiten …“ im Passe-partout-Format-Menü öffnet den Tab; Dezimalkomma erlaubt, ⏎ übernimmt) für beliebige positive Verhältnisse, auch extreme wie 10:1, 1:8, 32:9 oder 2,76:1 (Standard 32:9); die Grenzen 1:4 bis 5,33:1 und die Pixelgrenzen betreffen nur Kameraformate, das Fenster ist nur mindestens 2 Pixel groß. Bei ungültiger Eingabe (0, leer, negativ) erscheint ein Hinweis und der letzte gültige Wert bleibt. Ist das Passe-partout-Format gleich dem Kameraformat, gibt es keine Balken. „Füllen“/„Ganzes Bild“ gilt für das Fenster zwischen den Balken. Das Passe-partout-Format ist immer sichtbar und wählbar, auch bei ausgeschaltetem Passe-partout – dann ändert sich am Stream nichts; so lässt sich der Übergang vorbereiten, der Schalter blendet die Balken dann animiert ein. Das Passe-partout gehört zum Bildinhalt, nicht zum Format: Ein-/Ausschalten und ein anderes Passe-partout-Format wirken **live** in der Kamera des gewählten Formats, auch während sie genutzt wird – die Balken erscheinen bzw. verschwinden zeitbasiert mit dem gewählten **Übergang** (siehe unten). Ein anderes Kameraformat gilt (wie bisher) erst für neu geöffnete Kameras. Die bisherige Einstellung „Grundformat“ (1.4) wird als Passe-partout-Format übernommen. Die Erweiterung ist dafür unverändert.
  - **Übergang** (ab 1.5): Tab „Passe-partout“ (bis 1.7.0 im Tab „Freeze“), Abschnitt „Balken einblenden“, gilt für Ein-/Ausschalten und für den Wechsel des Passe-partout-Formats, im Stream und in der Vorschau. Standard ist „Standard (sanftes Federn)“ – das bisherige Verhalten (0,8 s, leichtes Nachfedern, kurzer Zoom). Weitere: *Dezent* – Gleiten (0,6 s, Cubic-Ease ohne Federn/Zoom), Einblenden (0,5 s, Balken stehen an der Zielposition, Deckkraft 0→100 %), Mitführen (0,9 s, das Bild skaliert ruhig mit statt mit dem Fenster gestaucht zu werden), Weiche Kante (0,8 s, Innenkante läuft während der Bewegung über ~3,5 % weich aus); *Filmisch* – Kinovorhang (1,4 s, oben/links ~80 ms vor unten/rechts, Ease-out), Abblende (0,8 s, in die Balkenfarbe ab- und wieder aufblenden), Irisblende (1,0 s, Ellipse zieht sich zusammen, öffnet als abgerundetes Rechteck im neuen Format), Vignette (1,2 s, Abdunklung von den Ecken; nur mit dunklen Balkenfarben sinnvoll – die App weist darauf hin); *Verspielt* – Gummiband (1,1 s, kräftige gedämpfte Feder mit Zoom), Wischer (0,7 s, linke/obere Kante zuerst, Fenster kurz nicht zentriert; Richtung wie der Zuschauer sie sieht, auch gespiegelt), Jalousie (0,9 s, je Balken 4 zeitversetzt aufziehende Streifen); *Spektakulär* – Glitch (0,5 s, stufiges Springen zwischen altem und neuem Format mit versetzten Bildstreifen; Hinweis zur Fotosensibilität). **Dauer** per Schieberegler, je Übergang gespeichert (Doppelklick auf „Dauer“: Standardwert). **Balkenfarbe** (Tab „Passe-partout“, bis 1.7.0 Einstellungen › Ausgabe; Standard Schwarz) gilt global für alle Balken, auch für die Ränder bei „Ganzes Bild“. **▶︎ Vorschau** spielt den Übergang nur in der App-Vorschau ab (aus → ein → aus, bzw. bei eingeschaltetem Passe-partout aktuelles → Vergleichsformat → aktuelles); der Stream bleibt unverändert. Ohne Live View wird dafür ein Testbild gezeigt. Ein neues Ziel mitten im Übergang startet am aktuellen Zustand (Abblende bei der aktuellen Dunkelheit; Einblenden/Jalousie/Glitch beim überwiegenden Format).
  - Sichtbar sind die Kamera der gewählten Voreinstellung, „WebcamWizard Preset A (…)“, „… Preset B (…)“ und jede Kamera, die gerade genutzt wird. In der Videocall-App muss die passende Kamera „WebcamWizard …“ gewählt werden. Die App rendert nur für die gewählte und die gerade genutzten Kameras Bilder.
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
- **Einstellungen (⌘,)** › Erscheinungsbild:
  - Erscheinungsbild: System, Hell oder Dunkel (auch im Menü „Darstellung“).
  - Verschlusszeit als Winkel anzeigen. Bildfrequenz „Automatisch“ (Standard: aus Winkel und Zeit der Kamera abgeleitet, sonst zuletzt abgeleiteter Wert oder 25 fps) oder fest wählbar.
- **Bedienung ohne Maus und Bewegung:** Ein angeklicktes Rad lässt sich mit ← und → verstellen. VoiceOver kann die Räder bedienen. „Bewegung reduzieren“ aus den macOS-Einstellungen wird beachtet.

## Aufbau

| Teil | Ordner | Aufgabe |
| --- | --- | --- |
| `LumixPTP` | `Packages/LumixPTP` | PTP-Protokoll und Panasonic-Befehle über ImageCaptureCore, mit Unit-Tests |
| `lumix-probe` | `Packages/LumixPTP/Sources/lumix-probe` | Test- und Diagnosetool für die Kommandozeile |
| `WebcamWizard.app` | `LumixCam` | Vorschau, Quelle (Lumix/Webcam), Freeze und Galerie, Räder, Einstellungen; liefert Bilder an die virtuelle Kamera |
| Camera Extension | `LumixCameraExtension` | CoreMediaIO-Kameras „WebcamWizard …“ (eine pro Seitenverhältnis), ersetzt das alte DAL-Plugin |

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
xcodebuild -project LumixCam.xcodeproj -scheme WebcamWizard -configuration Debug -derivedDataPath build build
```

Das Ergebnis ist `build/Build/Products/Debug/WebcamWizard.app` (Target und Schema heißen „WebcamWizard“, das Projekt weiter „LumixCam“).
Alternativ `LumixCam.xcodeproj` in Xcode öffnen und ▶︎ drücken. Vorschau und Steuerung funktionieren auch ohne
installierte virtuelle Kamera.

Mit dem Startargument `-designPreview` zeigt die App nur die Räder mit Beispielwerten, ohne Kamera:
```bash
open -n build/Build/Products/Debug/WebcamWizard.app --args -designPreview
```

## Virtuelle Kamera aktivieren

macOS lädt eine Camera Extension nur mit Signierung durch ein **bezahltes Apple-Developer-Team**.
Das kostenlose „Personal Team“ reicht dafür nicht; Xcode meldet dann einen Provisioning-Fehler.

1. Xcode → Einstellungen → Accounts: Das bezahlte Team muss in der Liste stehen. Seine Team-ID in
   `project.yml` bei `DEVELOPMENT_TEAM` eintragen und `xcodegen generate` ausführen.
2. Mit Signierung bauen (ohne `CODE_SIGNING_ALLOWED=NO`) und `WebcamWizard.app` **nach /Programme kopieren**.
3. Die App von dort starten, **Virtuelle Kamera → Installieren** klicken und unter
   *Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Kameraerweiterungen* erlauben.
4. In FaceTime, Zoom usw. die Kamera **„WebcamWizard …“** mit dem in der App gewählten Seitenverhältnis wählen (z. B. „WebcamWizard 16:9“). Ohne Bilder aus der App, etwa weil sie nicht läuft
   oder Live View aus ist, zeigt die virtuelle Kamera nach 1 s ein Platzhalterbild (WebcamWizard-Symbol, „Warte auf Kamerabild …“).

### Update / Neuinstallation

**Ab Version 1.3.1 aktualisiert die App die Erweiterung beim Start selbst:** Sie fragt macOS einmal pro
Start, welche Version der Erweiterung installiert ist (`OSSystemExtensionRequest.propertiesRequest`). Ist eine
installierte, nicht entfernte Version älter (Build-Nummer `CFBundleVersion`) als die in der App enthaltene, stellt
sie dieselbe Aktivierungsanfrage wie „Installieren“; macOS ersetzt die alte Erweiterung. Im Status und Log steht
z. B. „Virtuelle Kamera wird aktualisiert (1.1 → 1.3.1) …“, danach „aktualisiert“, „Neustart nötig“ oder die
Fehlermeldung. Will macOS eine Freigabe, steht der Hinweis auf *Systemeinstellungen → Allgemein → Anmeldeobjekte &
Erweiterungen → Kameraerweiterungen* da – dort „WebcamWizard Kamera“ erlauben.

- **Nicht automatisch:** die Erstinstallation (nie installiert) und eine vom Benutzer entfernte Erweiterung
  („Entfernen“, auch solange sie bis zum Neustart „waiting to uninstall“ ist). Dafür „Installieren“ klicken.
- **Laufende Videocalls:** Beim Ersetzen beendet macOS die alte Erweiterung. Eine gerade in Zoom/Discord/FaceTime
  genutzte WebcamWizard-Kamera bricht dabei kurz ab bzw. verschwindet; danach die Kamera in der App neu auswählen.
  Die App meldet das im Status, bevor sie die Anfrage stellt. Wer das vermeiden will, startet die neue App-Version
  nicht während eines Calls.
- Solange die neue Version auf Freigabe wartet, ist **keine** WebcamWizard-Kamera aktiv (die alte ist schon abgemeldet) –
  in Videocall-Apps erscheint sie dann erst nach der Freigabe (ggf. App neu starten).

Manuell geht es weiterhin: „Installieren“ (ersetzt eine ältere Version) oder „Entfernen“, dann „Installieren“.
Nach Änderungen an der Erweiterung muss die Build-Nummer (`CURRENT_PROJECT_VERSION`) steigen, sonst sieht die
App keinen Grund zur Aktualisierung.
**Das gilt auch für das Update mit den wählbaren Seitenverhältnissen:** Die alte Erweiterung kennt nur 16:9 und 4:3
und nicht den Steuerkanal zur App. Ebenso für Version 1.2 (zwei eigene Kameras A/B): Die Erweiterung 1.1 kennt nur eine Kamera „Eigenes“. Version 1.3 benennt A/B in „Preset A“/„Preset B“ um; die Erweiterung erzeugt die Namen, also auch hier neu installieren, sonst heißen die Kameras weiter „Eigenes A/B“ (funktionieren aber).
Nach der Neuinstallation die Kamera in den Videocall-Apps neu auswählen.

### Umbenennung LumixCam → WebcamWizard (1.6)

Seit 1.6.1 schreibt sich der Name „WebcamWizard“ (kleines c, vorher „WebCamWizard“); sonst gilt alles hier Gesagte unverändert.

Sichtbarer Name (Dock, Menüleiste, Fenster, „Über“) und Bundle-Name sind jetzt „WebcamWizard“, die App liegt als
`/Applications/WebcamWizard.app`. **Unverändert** bleiben Bundle-IDs (`com.lumixcam.LumixCam`, Erweiterung
`com.lumixcam.LumixCam.CameraExtension`), App-Group, Kamera-Namen „LUMIX GH7 …“ und die Erweiterung selbst (1.3.1, Build 8).
Einstellungen, Kamera-Berechtigung, LUTs und Freezes bleiben dadurch erhalten, und es ist keine neue Freigabe nötig.

**Die alte `/Applications/LumixCam.app` nicht löschen (vorerst).** macOS merkt sich zu jeder Systemerweiterung die
enthaltende App (`/Library/SystemExtensions/db.plist`: `container.bundlePath = /Applications/LumixCam.app`). Wird diese
App gelöscht (Papierkorb), kann macOS die Erweiterung deinstallieren (Apple beschreibt das für das Löschen der enthaltenden App); danach bräuchte „Installieren“ in WebcamWizard eine
neue Freigabe. Gleiche Versionsnummer bedeutet: WebcamWizard stellt beim Start keine Aktivierungsanfrage, die Erweiterung
bleibt der alten App zugeordnet. Beim nächsten Update der Erweiterung (höhere Build-Nummer) aktiviert WebcamWizard sie aus
dem eigenen Bundle; danach steht WebcamWizard als Container in `db.plist` (prüfen mit
`plutil -p /Library/SystemExtensions/db.plist | grep bundlePath`), und erst dann kann `LumixCam.app` weg.
Bis dahin liegen zwei Apps mit derselben Bundle-ID in /Programme; zum Starten immer WebcamWizard nehmen.

### Kameranamen „WebcamWizard …“ und neues Platzhalterbild (App 1.6.4, Erweiterung 1.3.2)

Die virtuellen Kameras heißen jetzt „WebcamWizard 16:9“, „WebcamWizard 4:3“, „WebcamWizard Preset A (5:4)“ usw.
(vorher „LUMIX GH7 …“), der versteckte Eingang „WebcamWizard Eingang“, die Erweiterung in den Systemeinstellungen
„WebcamWizard Kamera“. Geräte- und Stream-IDs sind unverändert, Videocall-Apps behalten also ihre Kamerawahl;
manche Apps (z. B. Discord) zeigen den alten Namen aber bis zu ihrem Neustart. Die App erkennt alte und neue Namen
(Quellen-Filter, Eingangsgerät), funktioniert also auch, solange noch die alte Erweiterung läuft.
Das Platzhalterbild (ohne Bilder aus der App) zeigt das WebcamWizard-Symbol mit „Warte auf Kamerabild …“
(Vorschau: `docs/platzhalter-16x9.png`, `docs/platzhalter-9x16.png`). Das Symbol liegt als
`LumixCameraExtension/PlaceholderIcon.png` in der Erweiterung; nach Änderungen am App-Symbol neu erzeugen mit
`"/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool" Icon/Base.lproj/WebcamWizard.icon --export-image --output-file LumixCameraExtension/PlaceholderIcon.png --platform macOS --rendition Default --width 320 --height 320 --scale 2`
(und die Build-Nummer der Erweiterung erhöhen).
Weil sich die Erweiterung ändert, aktiviert WebcamWizard sie beim Start aus dem eigenen Bundle; danach ist eine neue
Freigabe nötig, und `db.plist` nennt `/Applications/WebcamWizard.app` als Container.

### Neue Bundle-IDs com.webcamwizard (App 1.7.18, Erweiterung 1.3.2 Build 10)

App, Erweiterung und App Group heißen jetzt `com.webcamwizard.WebcamWizard`,
`com.webcamwizard.WebcamWizard.CameraExtension` und `<Team-ID>.com.webcamwizard.WebcamWizard` (vorher
`com.lumixcam.LumixCam…`). Der Mach-Service der Erweiterung ergibt sich daraus (`<Team-ID>.<ID der Erweiterung>`) und
liegt damit wie verlangt unter der App Group. Für macOS ist das eine **neue** App mit einer **neuen** Erweiterung:
Einstellungen, Kamera-Berechtigung und Freezes der alten ID werden nicht übernommen (keine Migration), die neue
Erweiterung braucht einmal „Installieren“ (Einstellungen → Virtuelle Kamera) und die Freigabe in den Systemeinstellungen.
Ein automatisches Update gibt es dafür nicht, weil keine Erweiterung mit der neuen ID installiert ist.

Die Geräte- und Stream-UUIDs der virtuellen Kameras sind unverändert, damit Videocall-Apps ihre Auswahl behalten.
Deshalb die **alte Erweiterung `com.lumixcam.LumixCam.CameraExtension` entfernen**, sonst bieten zwei Erweiterungen
Kameras mit denselben UUIDs an. Abmelden kann sie nur eine App, die sie enthält, also ein Build mit der alten ID
(bis 1.7.17): diesen nach /Programme legen, starten, Einstellungen → Virtuelle Kamera → „Entfernen“, Passwort
bestätigen, App beenden und in den Papierkorb legen; nach einem Neustart ist die alte Erweiterung weg
(`systemextensionsctl list`). Danach kann auch `/Applications/LumixCam.app` weg.

## App-Symbol

Das Symbol (Kamera, deren Blitz ein Spinnennetz ist, darüber ein Zauberstab) ist ein Icon-Composer-Dokument:
`Icon/Base.lproj/WebcamWizard.icon`. Die Ebenen liegen einzeln als SVG unter `docs/icon-layers/` (mit Anleitung und
Generator-Skript), eine Vorschau unter `docs/WebcamWizard-icon-512.png`.
Eine englische Variante liegt unter `Icon/en.lproj/WebcamWizard.icon`, wird aber nicht gebaut: actool kann zwei
`.icon`-Dateien nicht als Sprachvarianten zusammenführen („Identical key for two renditions“), und macOS zeigt ein
App-Symbol unabhängig von der Sprache. In `project.yml` ist deshalb nur das Base-Icon eingebunden.

## Prüfen

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path Packages/LumixPTP
```
(Mit den Command Line Tools allein schlägt `swift test` fehl, weil dort XCTest fehlt.)

Diagnose mit `lumix-probe` (die App vorher beenden, es darf nur eine App mit der Kamera verbunden sein):

| Aufruf | Zweck |
| --- | --- |
| `swift run --package-path Packages/LumixPTP lumix-probe ~/Desktop/frames 30` | 30 Live-View-Frames speichern, Einstellungen und fps ausgeben |
| `LUMIX_SIZE=640x480 swift run … lumix-probe` | wie oben, mit gewünschter Live-View-Größe |
| `LUMIX_SIZECHANGE=1 swift run … lumix-probe` | Größe bei laufendem Bild mehrfach wechseln |
| `LUMIX_PROPS=1 swift run … lumix-probe` | rohe Antworten der Belichtungs- und Modus-Properties |
| `LUMIX_WBTEST=1 swift run … lumix-probe` | Farbtemperatur testweise setzen und zurückstellen |
| `LUMIX_REPORT=~/Desktop/bericht.txt swift run … lumix-probe` | Kamera-Bericht wie in der App (siehe unten) |

## Andere Lumix-Modelle testen

Entwickelt und getestet ist die App mit einer DC-GH7. Andere Modelle (GH5, G9, S5, S9 …) sprechen
dasselbe Panasonic-PTP, unterscheiden sich aber im Detail. Wer ein anderes Modell hat, hilft mit
einem Kamera-Bericht:

1. Kamera auf USB-Modus „PC(Tether)“ stellen, anschließen, WebcamWizard starten.
2. Kamera-Tab → Abschnitt „Diagnose“ → **Kamera-Bericht exportieren…** und die Textdatei sichern.
3. Die Datei als Issue auf GitHub anhängen.

Der Bericht liest nur: App- und macOS-Version, Modell, USB-IDs, PTP-DeviceInfo (Firmware,
unterstützte Befehle, Events, Properties), die Live-View-Größen (0x9414), jede bekannte Einstellung
(0x9108/0x9402) als Hex mit Ergebniscode sowie Größe und Kopfdaten (bis 1024 Byte vor dem JPEG) von drei
Live-Bildern. Er enthält **keine Bilddaten und keine Seriennummer** und verstellt nichts an der
Kamera. Läuft Live View, beschreibt er nur Bilder, die die App ohnehin holt – die Ausgabe bleibt
unberührt. Ist Live View aus, startet er es kurz (ohne Größenwechsel) und stoppt es wieder.

## Fehlersuche

| Problem | Lösung |
| --- | --- |
| „Keine Lumix-Kamera gefunden“ | USB-Modus PC(Tether)? Anderes Kabel oder anderen Port probieren. Fotos, Digitale Bilder und Dragonframe schließen. |
| Status orange, Bild eingefroren | „Neu verbinden“. Hilft das nicht, ist meist die Kamera selbst hängen geblieben: aus- und einschalten. |
| Rad grau mit Hinweis | Die Kamera lässt den Wert im aktuellen Modus nicht zu. Belichtungsmodus wechseln (Foto: Modus-Rad, Video: Menü Kreativ-Video). |
| Wert springt zurück, orangener Hinweis | Die Kamera hat den Wert abgelehnt (z. B. außerhalb des erlaubten Bereichs). |
| Webcam fehlt in der Quellen-Liste | Kamera-Zugriff für WebcamWizard erlauben (Systemeinstellungen → Datenschutz & Sicherheit → Kamera). Die eigenen „WebcamWizard …“-Kameras sind absichtlich ausgeblendet. |
| „WebcamWizard …“ fehlt in Apps | Erweiterung installiert und erlaubt? App in /Programme? Videocall-App nach der Freigabe neu starten. Es erscheinen die Kamera der gewählten Voreinstellung sowie „WebcamWizard Preset A (…)“ und „… Preset B (…)“ (in der App: Eigene Kamera A/B). |
| Logs der Erweiterung | `log stream --predicate 'subsystem == "com.webcamwizard.WebcamWizard.CameraExtension"'` |
