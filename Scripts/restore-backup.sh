#!/bin/bash
# Stellt eine Sicherung der Family-AI-Server-App wieder her.
#   Scripts/restore-backup.sh "/Volumes/…/family-ai-2026-11-29_03-00" [Datenordner]
# Standard-Datenordner: ~/Library/Application Support/Family AI Server/data
# Der aktuelle Datenordner wird NICHT gelöscht, sondern daneben als "data.before-restore-<Zeit>" aufgehoben.
# Die App muss beendet sein. OpenRouter-Schlüssel liegen im Schlüsselbund und nicht in der Sicherung:
# nach einer Wiederherstellung auf einem neuen Mac in der Verwaltung bei jeder Person neu eintragen.
set -euo pipefail

SRC="${1:-}"
DATA="${2:-$HOME/Library/Application Support/Family AI Server/data}"
[ -n "$SRC" ] && [ -d "$SRC" ] || { echo "Aufruf: $0 <Sicherungsordner> [Datenordner]"; exit 2; }
[ -f "$SRC/family-ai.sqlite" ] || { echo "Fehler: $SRC enthält keine family-ai.sqlite – das ist keine Sicherung."; exit 2; }

if [ -z "${FAI_RESTORE_SKIP_RUNNING_CHECK:-}" ] && pgrep -f "Family AI Server.app/Contents/MacOS/FamilyAIServer" >/dev/null; then
  echo "Fehler: Family AI Server läuft noch. Bitte die App über das Menü beenden und es erneut versuchen."
  exit 3
fi

# Prüfen, dass die Sicherung lesbar ist, bevor irgendetwas angefasst wird (auf einer Kopie, die Sicherung bleibt unverändert)
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cp "$SRC"/family-ai.sqlite* "$TMP"/
CHECK="$(sqlite3 "$TMP/family-ai.sqlite" 'PRAGMA integrity_check;' 2>&1 || true)"
[ "$CHECK" = "ok" ] || { echo "Fehler: Die Datenbank in der Sicherung ist beschädigt ($CHECK). Nimm eine ältere Sicherung."; exit 4; }
USERS="$(sqlite3 "$TMP/family-ai.sqlite" 'select count(*) from users;')"
MSGS="$(sqlite3 "$TMP/family-ai.sqlite" 'select count(*) from messages;')"
echo "Sicherung ist in Ordnung: $USERS Personen, $MSGS Nachrichten."

if [ -e "$DATA" ]; then
  KEEP="$DATA.before-restore-$(date +%Y-%m-%d_%H-%M-%S)"
  mv "$DATA" "$KEEP"
  echo "Bisherige Daten aufgehoben unter: $KEEP"
fi
mkdir -p "$(dirname "$DATA")"
ditto "$SRC" "$DATA"
chmod 700 "$DATA" 2>/dev/null || true
[ -f "$DATA/family-ai.sqlite" ] || { echo "Fehler: Wiederherstellung unvollständig."; exit 5; }
echo "Fertig: $DATA ist wiederhergestellt. App jetzt starten."
echo "Hinweis: OpenRouter-Schlüssel stehen im Schlüsselbund und sind nicht Teil der Sicherung."
