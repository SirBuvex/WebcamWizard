# CLAUDE.md

## Arbeitsweise
- Rollen: Die Hauptsitzung ist der Master. Der User schildert ihr Wünsche und Probleme. Der Master gibt jeden einzelnen Wunsch an einen eigenen Agenten weiter und schreibt dabei selbst keinen Code.
- Der Agent teilt seine Aufgabe bei Bedarf in Unteraufgaben auf und gibt sie an Unteragenten, sodass jeder Agent am Ende eine eng umrissene Aufgabe hat.
- Git:
  - Jeder Auftrag bekommt einen Branch nach dem Muster feature/<thema>, fix/<thema> oder chore/<thema>, abgezweigt von main.
  - Unteragenten arbeiten auf eigenen Branches in eigenen Worktrees.
  - Der Auftrags-Agent merged sie in seinen Branch.
  - Commits sind klein, auf Deutsch und enden mit der Zeile `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
  - Remote: `origin` auf GitHub (github.com/SirBuvex/WebcamWizard). Agenten pushen nichts; ihre Branches bleiben lokal.
- Merge nach main: Nur der Master merged, und erst nach ausdrücklichem OK des Users. Danach pusht der Master `main` nach `origin`.
- Bauen und Installieren: Der Auftrags-Agent baut aus seinem Branch, installiert nach /Applications und startet die App, damit der User testen kann. Ändert sich die Kamera-Erweiterung, erhöht er deren Build-Nummer und sagt, dass eine neue Freigabe nötig ist.
- Bericht: Jeder Agent berichtet knapp, mit Branch, Commits, Build-Ergebnis und dem, was nicht verifiziert ist.
