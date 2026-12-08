# Screenpen

Transparentes Zeichen-Overlay für macOS 14+ (Apple Silicon & Intel). Läuft ohne Dock-Symbol; Symbol in der Menüleiste (dort auch „Beenden“).

## Bauen
```sh
./build.sh        # → build/Screenpen.app und build/Screenpen.dmg
```
Benötigt nur die Xcode Command Line Tools.

## Shortcuts (global)
| Kürzel | Funktion |
|---|---|
| ⌥⇧A | Zeichnen ↔ Maus (Klicks durchreichen) |
| ⌥⇧D | Zeichnungen ein-/ausblenden |
| ⌥⇧P | Werkzeugleiste ein-/ausklappen |
| ⌥⇧E | Alles löschen |
| ⌥⇧Z | Rückgängig |
| ⌥⇧S | Screenshot (Speichern unter …, Standard: Downloads) |
| ⌃⌥⇧S | Screenshot-Ausschnitt (Bereich aufziehen, dann Speichern unter …) |

Pfeil + ⇧ = 45°-Raster, Rechteck + ⇧ = Quadrat, Text: Enter = fertig, ⇧Enter = neue Zeile, Esc = fertig.

Alle Kürzel ausführlich: [SHORTCUTS.md](SHORTCUTS.md)

## Struktur
- `Sources/Overlay.swift` – transparente Panels pro Bildschirm, Zeichenlogik, Undo, Fading
- `Sources/DrawItem.swift` – Formen (Stift, Marker, Pfeil, Rechteck, Text) und Rendering
- `Sources/Toolbar.swift` – Werkzeugleiste (SwiftUI in nicht-aktivierendem Panel)
- `Sources/HotKeys.swift` – globale Shortcuts (Carbon, keine Bedienungshilfen-Freigabe nötig)
- `Sources/Screenshot.swift` – ScreenCaptureKit-Aufnahme + Sichern-Dialog
- `Sources/RegionSelector.swift` – Auswahl-Layer für den Ausschnitt-Screenshot

## Signatur & Bildschirmaufnahme-Berechtigung
`build.sh` signiert mit einem lokalen, selbstsignierten Zertifikat aus `signing/screenpen.keychain-db`
(wird beim ersten Build automatisch von `scripts/setup_signing.sh` erzeugt). Dadurch bleibt die
macOS-Berechtigung „Bildschirmaufnahme“ auch nach neuen Builds erhalten. Mit einer Ad-hoc-Signatur
ginge sie bei jedem Build verloren. Den Ordner `signing/` nicht weitergeben (enthält den privaten Schlüssel).
