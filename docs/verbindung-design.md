# Design-Spezifikation: Realistische Effekte „Schlechte Verbindung“

Ziel: Effekte, die aussehen wie eine echte Videokonferenz (Zoom, Teams, Meet, Discord, WebRTC allgemein) bei Paketverlust und Bandbreitenmangel. Alle Zeitangaben bei 30 fps (1 Frame ≈ 33 ms). Umsetzung nur mit Core Image und ImageIO, keine Metal-Shader.

## 0. Was echte Clients tun (Kurzfassung der Recherche)

- **Paketverlust:** Der Empfänger fordert fehlende Pakete per NACK neu an (kostet mindestens eine Round-Trip-Zeit). Klappt das nicht rechtzeitig, schickt er eine PLI/FIR-Anfrage, und der Sender erzeugt einen neuen Keyframe. Bis dahin **hält der Browser das letzte gute Bild fest**. Kaputte Frames werden verworfen und nicht verschmiert dargestellt. Verschmieren gab es bei älteren Systemen, die über die Lücke hinweg weiterdekodiert haben. Typische Hänger dauern wenige Sekunden, im Extremfall 20–30 s.
- **Bandbreite (GCC):** Bei Überlast sinkt die Schätzung sofort auf das 0,85-Fache der empfangenen Rate. Danach steigt sie um höchstens **8 % pro Sekunde**. Bei Verlust über 10 % wird die Rate um das (1 − 0,5·Verlust)-Fache gesenkt, unter 2 % steigt sie um 5 % je Rückmeldung. Fazit: **Der Einbruch kommt schnell, die Erholung dauert lange.**
- **Auflösungsstufen (libwebrtc):** Der QualityScaler misst in Fenstern von 2 s. Ist der QP zu hoch oder werden mindestens 60 % der Frames verworfen, schaltet er eine Stufe herunter. Die Stufen ergeben sich abwechselnd aus den Faktoren 3/4 und 2/3. Aus 1280×720 wird so **960×540 → 640×360 → 480×270 → 320×180 → 240×135**. Bei 1080p ergibt sich 1440×810 → 960×540 → 720×405 → 480×270 usw. Nach dem ersten Herunterschalten prüft der Scaler seltener (2 s × 2,5 = 5 s), deshalb geht es **nur langsam wieder hinauf**.
- **degradationPreference:** „maintain-framerate“ (Kamera-Standard) senkt die Auflösung, „maintain-resolution“ (Bildschirmfreigabe) senkt die Bildrate in Schritten von 2/3. „balanced“ senkt zuerst die Bildrate und dann die Auflösung.
- **Simulcast:** Senden mehrere Teilnehmer, verschickt jeder parallel 1280×720 / 640×360 / 320×180. Bei schlechtem Netz schaltet der Server den Empfänger **hart** auf eine kleinere Ebene um. Das sieht man als abrupten Schärfesprung ohne Übergang.
- **Clients:** Zoom und Teams opfern das Video vor dem Ton. Teams nennt 240p als Mindeststufe. Zoom-Nutzer berichten von Einfrieren, Blockbildung und vereinzelt grünem Bild. Grüne oder graue Blöcke sind bei modernen Clients aber selten.
- **Artefakte bei niedriger Bitrate:** Grobe Quantisierung erzeugt Blockkanten in flachen Flächen. Ringing und Mosquito-Noise umgeben Kanten mit flimmerndem Saum. Verläufe zeigen Banding, weil die DC-Werte zu grob quantisiert werden. Die 4:2:0-Unterabtastung lässt die Farbe über Kanten bluten. Der Deblocking-Filter von H.264 glättet die Kanten der 4×4/8×8-Blöcke, deshalb wirkt das Bild **eher verschmiert und wachsig als blockig**: Haut wird plastisch, Haare werden zur Fläche.

## 1. Phase „Verbindung bricht ein“ (Dauer ca. 6–10 s)

| Zeit | Ereignis | Bild |
|---|---|---|
| 0,0–1,5 s | **Kurze Framedrops**: 3–6 Einzelhänger in unregelmäßigem Rhythmus (Abstände 4–15 Frames). Jeder Hänger dauert 2–5 Frames (66–166 ms). | Volle Auflösung. Ab ~0,8 s steigt der QP spürbar: Haut wird glatter, an Kanten leichtes Ringing. |
| 1,5–2,0 s | Mikroruckeln: Die effektive Bildrate fällt auf 20 bzw. 15 fps (jeden 2./3. Frame halten). | Wie oben |
| 2,0–3,5 s | **Längerer Hänger** (Warten auf den Keyframe): 20–45 Frames (0,7–1,5 s) **komplett eingefroren**. Kein Abdunkeln, kein Rauschen, das Standbild ist pixelgenau. | Standbild |
| ~3,5 s | Ein Keyframe kommt an, eventuell als Neuaufbau (Abschnitt 3). | Sofort **eine Stufe kleiner** (z. B. 640×360) und weich |
| 3,5–9 s | **Stufen nach unten**, je 2–3 s pro Stufe: 640×360 → 480×270 → 320×180. Zwischen den Stufen gibt es weiter vereinzelte Drops (alle 1–2 s ein Hänger von 2–4 Frames). | Mit jeder Stufe mehr Artefakte (siehe unten) |

Artefakte je Stufe:
- **960×540 / Qualität 0,6:** leichte Weichheit, Haut glatt, kaum Blöcke.
- **640×360 / 0,4:** Haare verlieren Struktur, Mosquito-Noise an Kontrastkanten (Brillenrand, Kragen), leichtes Chroma-Bluten.
- **480×270 / 0,25:** Verläufe an der Wand zeigen Banding, auf flachen Flächen erscheinen 8×8-Blöcke, Lippen- und Augenfarbe läuft aus.
- **320×180 / 0,12–0,18:** deutliche 8/16-Blöcke im Hintergrund, Gesicht als „Wachsmaske“, Farbflecken, bei Bewegung pumpt die Qualität.

## 2. Phase „Erholung“ (Dauer ca. 4–12 s)

Diese Phase gilt für das Ausschalten eines Dauereffekts und für den Übergang von einem Standbild zu Live.

1. **t = 0:** Ein Keyframe (IDR) kommt an. Das Bild ist **sofort konsistent und aktuell**, aber in der aktuellen niedrigen Stufe und mit hohem QP. Das Standbild springt also hart auf das neue Bild (ohne Überblendung), optional über den Neuaufbau aus Abschnitt 3.
2. **Die ersten 0,5–1 s:** Die P-Frames verbessern die Qualität bei gleicher Auflösung. Der JPEG-Faktor steigt von 0,15 auf 0,3, Blöcke werden weicher.
3. **Auflösungsstufen nach oben:** Jede Stufe kommt als **plötzliches Schärferwerden in einem einzigen Frame** (kein Überblenden), zum Beispiel 320×180 → 480×270 → 640×360 → 960×540 → voll.
   - Realistisch: 2–3 s Abstand je Stufe, weil der Scaler träge ist und GCC um höchstens 8 %/s steigt.
   - Für die App kürzer, damit es nicht langweilt: 0,6–1,0 s je Stufe, insgesamt 3–4 s.
4. Nach jedem Sprung ist das Bild 0,3–0,5 s lang etwas weich (höherer QP auf der neuen Stufe), dann steigt die Qualität. Gelegentlich gibt es noch einen Einzeldrop von 2 Frames.
5. Ende: voll, Qualität 1,0. Den Effekt erst dann entfernen, damit es keinen Doppelsprung gibt.

## 3. „Neuaufbau in Blöcken“ (realistische Variante)

Was tatsächlich passiert: Nach einem Verlust zeigt der Decoder das letzte gute Bild. Kommt der neue Frame nur teilweise an (einzelne Slices fehlen) oder wird das Bild per Intra-Refresh statt per Keyframe erneuert, werden **Bänder aus Makroblock-Zeilen (16 px hoch) neu**, während der Rest eingefroren bleibt. Die folgenden P-Frames korrigieren den Rest schrittweise.

- **Raster:** Bänder aus 1–4 Makroblock-Zeilen in der *aktuellen Stufen-Auflösung* (bei 320×180 ist eine MB-Zeile 16 px, auf 1080p also 96 px hoch). Optional gibt es innerhalb eines Bandes eine Kante: Links ist es schon neu, rechts noch alt, weil ein Slice in der Zeilenmitte endet.
- **Reihenfolge:** Grob von oben nach unten, aber nicht streng. 1–3 Bänder werden übersprungen und 2–6 Frames später nachgeholt.
- **Timing:** Der gesamte Neuaufbau dauert 6–15 Frames (0,2–0,5 s). Pro Frame kommen 1–3 Bänder hinzu.
- **Eingefrorene Bereiche** zeigen das Standbild unverändert. Neue Bereiche sind *live* und in der niedrigen Stufe (weich, JPEG 0,15–0,25).
- **Leichte Fehlerverschleierung:** Der eingefrorene Teil darf in den ersten 2–3 Frames minimal mitwandern, als würde er entlang eines Bewegungsvektors um 1–4 px verschoben. Das ist sparsam einzusetzen.
- **Keine bunten, grünen oder grauen Blöcke**, kein Rauschen und keine Farbverschiebung. Das gehört nur zu einer „Glitch“-Variante.

## 4. Dauereffekt „Schlechte Auflösung“

Kette pro Frame:
1. Herunterskalieren auf **480×270** (Stufe „mäßig“) oder **320×180** (Stufe „schlecht“) mit Lanczos oder affiner Skalierung samt Weichzeichnen. Das Seitenverhältnis bleibt erhalten, im Hochformat entsprechend 270×480 bzw. 180×320.
2. **Chroma-Unterabtastung:** Die Farbe wird zusätzlich halbiert (4:2:0) und etwas weicher gemacht.
3. **Echtes JPEG** mit Qualität **0,15–0,30**. Das erzeugt 8×8-Blöcke, Ringing und Banding von selbst.
4. Optional ein **leichtes Deblocking**: ein Gaussian Blur mit Radius 0,4–0,6 px auf dem kleinen Bild. Dadurch wird es „verschmiert statt blockig“, wie bei H.264.
5. **Weiches Hochskalieren** (bilinear, *nicht* nearest) auf die Ausgabegröße.
6. **Zeitflackern:** Die JPEG-Qualität schwankt pro Frame zufällig um ±0,05, alle 1–3 s wird sie für 5–10 Frames um 0,1 abgesenkt (Pumpen bei Bewegung bzw. Keyframe). Alle 3–6 s gibt es einen Einzeldrop von 2–3 Frames.

## 5. Umsetzung mit Core Image / ImageIO (Parameter)

**Skalieren**
- Herunterskalieren: `CILanczosScaleTransform` (`inputScale` = Zielhöhe/Quellhöhe, `inputAspectRatio` = 1) oder `image.transformed(by: CGAffineTransform(scaleX: s, y: s))`. Bei Faktoren unter 0,5 vorher `CIGaussianBlur` mit Radius ≈ 0,5/s anwenden, sonst entsteht Aliasing.
- Hochskalieren: `image.samplingLinear().transformed(by: …)` für den realistischen Look. `samplingNearest()` nur für den Stil „Pixel“ verwenden, nicht für die realistischen Effekte.
- Danach immer `.cropped(to: ziel.extent)`. Bei Blur vorher `.clampedToExtent()`, damit die Ränder nicht dunkel werden.

**Echtes JPEG (Kern des Looks)**
- `ciContext.jpegRepresentation(of: klein, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: q])`, danach `CIImage(data:)`.
- Alternativ geht es über `CGImageDestinationCreateWithData` + `kCGImageDestinationLossyCompressionQuality`, das gibt mehr Kontrolle und kann den CGImage-Weg wiederverwenden.
- Bei 320×180 bzw. 480×270 sind das 57.600 bzw. 129.600 Pixel. Das ist in wenigen ms machbar und damit tauglich für 30 fps. Einen **eigenen** `CIContext` wiederverwenden und nicht pro Frame neu anlegen. Die Kodierung ist ein GPU→CPU-Roundtrip, darum nur auf dem kleinen Bild arbeiten und **nie auf voller Auflösung**.
- Qualitätswerte: voll 1,0 · 960×540: 0,6 · 640×360: 0,4 · 480×270: 0,25 · 320×180: 0,12–0,18 · direkt nach dem Keyframe: −0,1.
- Hinweis: Apples JPEG-Encoder kann je nach Qualitätswert intern selbst 4:2:0 verwenden. Bei Qualität ≤ 0,3 ist das Chroma-Bluten deshalb oft schon vorhanden. Erst im Test prüfen, ob Schritt 2 überhaupt nötig ist.

**Chroma-Unterabtastung (falls nötig)**
- Luma: `CIColorMatrix` mit R=G=B-Vektor (0,299; 0,587; 0,114) ergibt Y.
- Chroma: Das Original wird auf ½ (oder ¼ für „schlecht“) verkleinert, mit `CIGaussianBlur` Radius 1,0 weichgezeichnet und bilinear zurückskaliert.
- Zusammensetzen: Das Chroma-Bild liefert die Farbe, das Luma-Bild die Helligkeit, mit `CILuminosityBlendMode` (inputImage = Luma, background = weiche Farbe). So bleiben Kanten scharf in der Helligkeit, die Farbe blutet aber über Kanten. Das ist günstig und ohne eigene Kernel machbar.

**Deblocking / „verschmiert statt blockig“**
- `CIGaussianBlur` mit Radius 0,5 auf dem kleinen Bild nach dem JPEG, oder `CIMedianFilter` (wirkt wie Wachs auf der Haut). Leichtes `CINoiseReduction` (noiseLevel 0,02, sharpness 0) verstärkt den Plastik-Look.

**Banding**
- Meist durch JPEG ≤ 0,2 schon vorhanden. Zusätzlich `CIColorPosterize` mit `inputLevels` 24–32 (subtil) **nur in der schlechtesten Stufe**. Werte unter 16 wirken künstlich.

**Framedrops / Hänger**
- Das letzte Ausgabebild cachen und für die angegebene Frame-Zahl erneut ausgeben. Ein Zufallsgenerator mit Seed sorgt für reproduzierbare Rhythmen. Hänger-Längen in Frames: kurz 2–5, lang 20–45.

**Neuaufbau in Blöcken / Zeilen**
- Die Maske ist ein `CIImage` aus weißen Rechtecken: `CIImage(color: .white).cropped(to: band)`, mehrere per `composited(over:)` vereint, auf schwarzem Grund. Die Bandhöhe beträgt 16 px × (Ausgabehöhe / Stufenhöhe).
- `CIBlendWithMask` mit inputImage = neues (degradiertes Live-)Bild, background = eingefrorenes Bild, mask = Maske. Die Maskenkanten bleiben hart, **kein Feathering**.
- Verschleierungs-Drift: Das eingefrorene Bild mit `transformed(by: translationX: dx, y: dy)` um 1–4 px verschieben, nur in den ersten 2–3 Frames.

**Stufenschaltung**
- Die Tabelle der Stufen leitet sich aus der Quellgröße mit den Faktoren 3/4 und 2/3 ab: 1, 3/4, 1/2, 3/8, 1/4, 3/16. Stufenwechsel geschehen immer hart im nächsten Frame, nur die JPEG-Qualität darf über 5–15 Frames gleiten.

## Quellen

- https://bloggeek.me/fixing-packet-loss-webrtc/ – NACK/RTX, PLI/FIR, Einfrieren bis zum Keyframe, Verschmieren bei älteren Systemen
- https://groups.google.com/g/discuss-webrtc/c/omveQB6Jq5A – Freeze von ca. 3 s trotz NACK/PLI
- https://groups.google.com/g/discuss-webrtc/c/fHo1fWddpp4 – Freezes nach Paketverlust
- https://www.asterisk.org/?p=3096 – Video friert einige Sekunden ein, danach PLI und „Zurückschnappen“
- https://datatracker.ietf.org/doc/html/draft-ietf-rmcat-gcc-02 – GCC: β = 0,85, +8 %/s, Verlustschwellen 2 % / 10 %
- https://webrtc.googlesource.com/src/+/HEAD/modules/video_coding/utility/quality_scaler.cc – 2-s-Messfenster, 60 % Drop-Schwelle, Faktor 2,5 nach dem ersten Downscale
- https://webrtc.googlesource.com/src/+/HEAD/call/adaptation/video_stream_adapter.cc – Pixelschritte 3/5 bzw. 5/3, Bildrate 2/3, Verhalten je degradationPreference
- https://chromium.googlesource.com/external/webrtc/+/HEAD/media/base/video_adapter.cc – Skalierung abwechselnd 3/4 und 2/3
- https://lists.w3.org/Archives/Public/public-webrtc-logs/2019Aug/0051.html – maintain-framerate / maintain-resolution / balanced
- https://webrtc.googlesource.com/src/+/lkgr/video/config/simulcast.cc – Simulcast-Ebenen 720p/360p/180p
- https://aws.github.io/amazon-chime-sdk-js/modules/simulcast.html – Zuordnung von Bandbreite zu Simulcast-Ebenen
- https://docs.daily.co/docs/guides/architecture-and-monitoring/adaptive-bitrate.md – Ebenen 180p/360p/720p mit 10/15/30 fps
- https://community.zoom.com/t5/Meetings/Video-quality-suddenly-very-poor/td-p/38149 – Zoom opfert das Video für den Ton, Statistik-Tab
- https://learn.microsoft.com/microsoftteams/prepare-network – Teams: Mindeststufe 240p, Ton hat Vorrang
- https://learn.microsoft.com/en-us/answers/questions/4384253/microsoft-teams-bandwidth-requirement – Teams-Bitraten 360p/720p/1080p
- https://en.wikipedia.org/wiki/Compression_artifact – Blocking, Ringing, Mosquito-Noise, Banding, Fehler bis zum I-Frame
- https://en.wikipedia.org/wiki/Deblocking_filter – H.264-Deblocking auf 4×4/8×8-Kanten
- https://developer.apple.com/documentation/coreimage/cicontext/jpegrepresentation(of:colorspace:options:) – JPEG-Export aus CIContext

Hinweis: Zu Discord und Google Meet gab es keine offiziellen Angaben zur Adaption. Für beide gilt das WebRTC-Verhalten oben als Stellvertreter. Die Apple-Dokuseite ließ sich nicht im Volltext lesen, der Options-Schlüssel stammt aus der ImageIO-API.
