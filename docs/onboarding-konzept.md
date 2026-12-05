# Tour „Funktionen vorstellen“ (ab 1.7.2)

Konzept und Texte der Begrüßung. Code: `LumixCam/Onboarding/`, Renderings: `docs/splash-*.png`
(`scripts/render-ui.sh <ordner> splash`).

## 1. Interaktionsdesign

WebcamWizard ist eine Utility mit **transienter Haltung**: Man bedient sie nebenbei, während ein Videocall läuft.
Die Tour muss deshalb kurz, jederzeit abbrechbar und ohne Folgen für die Kamera sein.

| Entscheidung | Begründung |
| --- | --- |
| **Eigenes Fenster statt Sheet** | Ein Sheet hängt am Hauptfenster (das bei Nutzung über die Menüleiste geschlossen sein kann) und sperrt es. Das eigene Fenster ist nicht modal: Kamera, virtuelle Kamera und Hauptfenster laufen und bleiben bedienbar; es lässt sich verschieben oder schließen. |
| **Wann** | Beim ersten Start und **einmal nach einem Update mit neuer Hauptfunktion**. Schlüssel `onboardingSeenVersion` (gesehene Feature-Version, Vergleich numerisch mit `OnboardingKeys.featureVersion`, derzeit „1.7“). Weil vor 1.7.2 niemand den Schlüssel hat, sieht jeder die Tour beim ersten Start von 1.7.x genau einmal. Jederzeit wieder über **Hilfe › Funktionen vorstellen …**. |
| **Als gesehen gilt** | Jedes Schließen (Los geht’s, Überspringen, Esc, ⌘W, Schließknopf). Kein Nachfragen. |
| **„Nach Updates nicht mehr zeigen“** | Häkchen in der Fußzeile (`onboardingAutoShowDisabled`): danach öffnet sich die Tour nur noch über das Hilfe-Menü. |
| **6 Seiten** | Willkommen → drei Kernfunktionen → Steuerung im Call → Einrichtung. Die Einrichtung steht am Ende als „Bereit für den Call“; ist die virtuelle Kamera nicht aktiv, verlinkt die erste Seite direkt dorthin. |
| **Navigation** | Fortschrittspunkte (anklickbar, VoiceOver: „Seite n von 6: Titel“), Zurück / Weiter, ↩ = Weiter bzw. Los geht’s, ← / → blättern, Esc schließt, „Überspringen“ oben rechts. |
| **Kein Blockieren** | Öffnet 0,8 s nach dem Start, nachdem das Hauptfenster steht; Kamera-Suche und virtuelle Kamera starten unabhängig davon. Nicht im `-designPreview` und nicht im Render-Harness. |
| **Erst-Start oder Update** | Gibt es gespeicherte Einstellungen einer früheren Version (`outputAspect`, `freezeMode`, … im persistenten Bereich), lautet Seite 1 „Neu in WebcamWizard 1.7“ und „Steuerung im Call“ trägt das Abzeichen „Neu in 1.7“. Aus dem Hilfe-Menü: wie beim ersten Start. |

## 2. Texte (UX-Writing)

Leitlinien: Du-Form wie in der App, ein Satz Nutzen pro Seite, höchstens drei Punkte, Kürzel als Tasten-Kappen
rechts, keine Fachbegriffe ohne Not, keine Kürzel, die es nicht mehr gibt (kein HUD-Kürzel).

| # | Überschrift | Unterzeile | Punkte (Kürzel) |
| --- | --- | --- | --- |
| 1 | Willkommen bei WebcamWizard (Update: „Neu in WebcamWizard 1.7“) | Deine Lumix oder Webcam wird zur Kamera „WebcamWizard“ – für Zoom, Teams, Discord und Co. (Update: „Neue Oberfläche, Steuerung in der Menüleiste und mehr – hier ein kurzer Überblick.“) | Lumix per USB (PC-Tether) oder eine Webcam als Quelle · Im Call die Kamera „WebcamWizard …“ wählen · Freeze, Formate und Effekte – live, der Call läuft weiter |
| 2 | Formate und Passe-partout | Bestimme, welches Bildformat im Call ankommt, und rahme dein Bild live ein. | Kameraformat wählen, dazu „Eigene Kamera A/B“ mit freiem Seitenverhältnis · Passe-partout: Balken in deiner Farbe, mit Übergang (⌥⌘P) · Format wechseln (⌥⌘← ⌥⌘→) |
| 3 | Freeze und Galerie | Halte dein Bild an – als Standbild oder kurze Schleife. Live läuft im Hintergrund weiter. | Freeze und zurück zu Live, mit Übergang (⇧⌘F) · Jeder Freeze landet in der Galerie – ein Klick sendet ihn erneut (⌃⌘1–9) · Ausrichthilfe: vor „Zurück zu Live“ wieder genau in Position (⌥⌘A) |
| 4 | Effekte | Simuliere eine wackelige Verbindung, so echt wie im Call. Für Spaß unter Freunden. | Dauereffekte wie „Verbindung bricht ein“, Glitch oder VHS (⌥⌘1–5) · „Schlechte Verbindung“: einzelne Aussetzer auf Knopfdruck · Notschalter: alle Effekte sofort aus (⌥⌘0) |
| 5 | Steuerung im Call | Bedienen, ohne das Call-Fenster zu verlassen. | Menüleisten-Symbol: Status, Freeze, Galerie und Effekte mit einem Klick · Schwebende Steuerung über allen Fenstern – auch neben Calls im Vollbild · Alle Befehle und Kürzel in den Menüs „Steuerung“ und „Effekte“ |
| 6 | Bereit für den Call | So kommt dein Bild in die Videocall-App. | Aktiv: „Virtuelle Kamera aktiv“ · „In Zoom, Teams, Discord & Co. die Kamera „WebcamWizard …“ wählen“. Nicht aktiv: „Virtuelle Kamera nicht aktiv“ bzw. „… wartet auf Freigabe“, Weg: Systemeinstellungen › Allgemein › Anmeldeobjekte & Erweiterungen › Kameraerweiterungen › „WebcamWizard“, Knöpfe „Systemeinstellungen …“ und „Einstellungen …“ (Tab Virtuelle Kamera). Hinweis: „Diese Tour gibt es jederzeit wieder unter Hilfe › Funktionen vorstellen …“ |

Knöpfe: „Überspringen“, „Zurück“, „Weiter“, auf der letzten Seite „Los geht’s“. Häkchen: „Nach Updates nicht mehr
zeigen“.

## 3. Gestaltung und Bewegung

- Fenster 660 × 580 pt, transparente Titelleiste, am Hintergrund verschiebbar, kein Vollbild.
- Seite 1: das echte App-Symbol (`NSApp.applicationIconImage`) groß mit weichem Akzent-Schein.
- Seiten 2–5: kleine Szenen aus Formen und SF Symbols, mit echten Bausteinen der App: `SendStatusBadge`
  (LIVE/FREEZE), `MenuBarSymbol` (Menüleisten-Symbol in seinen Zuständen), Effekt-Symbole von `LiveEffectKind`,
  Farben aus `LiveTint` (folgen also einer Änderung der Freeze-Farbe).
- Liquid Glass (macOS 26+) für die schwebende Steuerung auf Seite 5 und den Hauptknopf (`.glassProminent`);
  davor Material bzw. `.borderedProminent`.
- Seitenwechsel: Feder-Animation, Gleiten in Blätterrichtung mit Überblendung. Szenen laufen als ruhige Schleife
  (Formate 16:9 → 4:3 → 1:1, LIVE ↔ FREEZE, Glitch, Menüleisten-Symbol live → Freeze → Effekt).
- **Bewegung reduzieren**: nur Überblenden, Szenen stehen still im aussagekräftigsten Zustand.
- Hell und Dunkel aus Systemfarben; Bild-Szenen sind in beiden gleich.

## 4. Barrierefreiheit

- Überschriften mit `isHeader`, jeder Punkt ein VoiceOver-Element mit Kürzel („…, Kurzbefehl ⇧⌘F“).
- Szenen sind dekorativ und für VoiceOver ausgeblendet; die Einrichtungs-Grafik nennt den Status.
- Seitenwechsel wird angesagt („Seite 3 von 6: Freeze und Galerie“).
- Vollständig per Tastatur bedienbar (↩, ←/→, Esc, Tab durch Knöpfe und Häkchen).

## 5. Renderings

`docs/splash-<n>-<seite>-light.png` / `-dark.png`, dazu `splash-1-willkommen-neu-light.png` (Update),
`splash-1-willkommen-nicht-aktiv-light.png` und `splash-6-einrichtung-nicht-aktiv-*.png`. Im Offscreen-Fenster
ist das Fenster nicht aktiv: Der Hauptknopf erscheint dort grau statt in der Akzentfarbe, Liquid Glass wird als
Material gezeichnet.
