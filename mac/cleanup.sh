#!/bin/bash
# Removes everything setup.sh added for a Claude Code support session.
#
# Run:   bash cleanup.sh          (dry run: bash cleanup.sh --dry-run)
#   1. Logs out of the Claude account (claude auth logout).
#   2. Deletes ~/ClaudeSupport/config (credentials, history, transcripts).
#   3. Deletes only the fixed paths below, and only those that did not exist before
#      the visit (state.txt). Parent folders go only if we created them and they are empty.
#   4. Removes Claude Code keychain items that are new since setup, after confirmation.
#   5. Verifies every path, then deletes ~/ClaudeSupport.
# Safe to run twice. Without state.txt it touches nothing outside ~/ClaudeSupport.

set -u

DRY_RUN=0
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        *) echo "Unknown option: $arg"; exit 2 ;;
    esac
done

# ---------------------------------------------------------------------------
# Fixed locations. Keep in sync with setup.sh. No wildcards.
# ---------------------------------------------------------------------------
SUPPORT_ROOT="$HOME/ClaudeSupport"
CONFIG_DIR="$SUPPORT_ROOT/config"
WORK_DIR="$SUPPORT_ROOT/work"
STATE_FILE="$SUPPORT_ROOT/state.txt"
LOG_FILE="$SUPPORT_ROOT/cleanup.log"
CLAUDE_BIN="$HOME/.local/bin/claude"
TMP_ROOT="/private/tmp/claude-$(id -u)"
CLI_CACHE="$HOME/Library/Caches/claude-cli-nodejs"   # Claude Code's cache (MCP logs), seen on Windows

# Removed (recursively) only if they did not exist before the visit.
OWNED_PATHS=(
    "$HOME/.local/bin/claude"
    "$HOME/.local/share/claude"
    "$HOME/.local/state/claude"
    "$HOME/.cache/claude"
    "$HOME/.claude"
    "$HOME/.claude.json"
    "$TMP_ROOT"
    "$CLI_CACHE"
    "$HOME/.npm"          # the installer runs npm when Node.js is present (seen on Windows)
)
# Removed only if they did not exist before the visit AND are empty. Deepest first.
PARENT_DIRS=(
    "$HOME/.local/bin"
    "$HOME/.local/share"
    "$HOME/.local/state"
    "$HOME/.local"
    "$HOME/.cache"
)
# Our own session folders in the temp tree: the project path with non-alphanumerics as "-".
OWN_TMP_DIRS=(
    "$TMP_ROOT/$(printf '%s' "$WORK_DIR" | sed 's/[^A-Za-z0-9]/-/g')"
    "$TMP_ROOT/$(printf '%s' "$SUPPORT_ROOT" | sed 's/[^A-Za-z0-9]/-/g')"
)
# The same session folders inside the CLI cache, used when the client already had it.
OWN_CACHE_DIRS=(
    "$CLI_CACHE/$(printf '%s' "$WORK_DIR" | sed 's/[^A-Za-z0-9]/-/g')"
    "$CLI_CACHE/$(printf '%s' "$SUPPORT_ROOT" | sed 's/[^A-Za-z0-9]/-/g')"
)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
log() {
    [ "$DRY_RUN" = 1 ] && return 0
    [ -d "$SUPPORT_ROOT" ] || return 0
    printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "${2:-INFO}" "$1" >> "$LOG_FILE"
}

say() {
    local c=""
    case "${2:-}" in
        red) c='\033[31m' ;; green) c='\033[32m' ;; yellow) c='\033[33m' ;;
        cyan) c='\033[36m' ;; white) c='\033[1m' ;;
    esac
    printf "${c}%s\033[0m\n" "$1"
    log "$1" "${3:-INFO}"
}

run() {
    local desc="$1"; shift
    if [ "$DRY_RUN" = 1 ]; then say "[DryRun] $desc" cyan; return 0; fi
    log "STEP: $desc"
    "$@" || say "שגיאה ב: $desc" red ERROR
}

confirm() {
    if [ "$DRY_RUN" = 1 ]; then say "[DryRun] would ask: $1" cyan; return 1; fi
    local answer
    printf '%s [y/N] ' "$1"
    read -r answer
    case "$answer" in y|Y|yes|כ|כן) return 0 ;; *) return 1 ;; esac
}

file_hash() { if [ -f "$1" ]; then md5 -q "$1"; else echo "missing"; fi }

claude_keychain_services() {
    security dump-keychain 2>/dev/null |
        sed -n 's/^.*"svce"<blob>="\(Claude Code[^"]*\)".*$/\1/p' | sort -u
}

HAVE_STATE=0
[ -f "$STATE_FILE" ] && HAVE_STATE=1

# existed PATH -> prints 1, 0, or "unknown" (unknown is treated as "existed", so it is kept)
existed() {
    [ "$HAVE_STATE" = 1 ] || { echo unknown; return; }
    local v
    v="$(grep -F "existed|$1|" "$STATE_FILE" | head -n 1 | cut -d'|' -f3)"
    echo "${v:-unknown}"
}
state_value() { grep "^$1|" "$STATE_FILE" 2>/dev/null | head -n 1 | cut -d'|' -f2-; }

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
echo
say "=== ניקוי סשן התמיכה של Claude Code ===" white
[ "$DRY_RUN" = 1 ] && say "מצב DryRun: רק מציג מה ייעשה, בלי לשנות כלום." cyan
cd "$HOME" || exit 1

if [ "$HAVE_STATE" = 1 ]; then
    say "state נטען: setup רץ ב-$(state_value created_at) עבור $(state_value user)."
else
    say "לא נמצא state.txt. מצב זהיר: לא אסיר תוכנה ולא אמחק כלום מחוץ ל-$SUPPORT_ROOT." yellow WARN
fi
WE_INSTALLED=0
[ "$(state_value installed_claude)" = "1" ] && WE_INSTALLED=1
# Versions our installer added to a versions folder left by an earlier install. Only when we
# installed Claude (so none is the client's) and state.txt lists the versions found before.
VERSIONS_DIR="$HOME/.local/share/claude/versions"
NEW_VERSION_DIRS=()
if [ "$WE_INSTALLED" = 1 ] && [ "$(state_value versions_recorded)" = "1" ] && [ -d "$VERSIONS_DIR" ]; then
    for v in "$VERSIONS_DIR"/* "$VERSIONS_DIR"/.[!.]*; do
        [ -e "$v" ] || [ -L "$v" ] || continue
        grep -qxF "version|$(basename "$v")" "$STATE_FILE" || NEW_VERSION_DIRS+=("$v")
    done
fi

# 1. Stop our Claude processes ---------------------------------------------
pids="$(pgrep -f "$HOME/.local/share/claude/versions/" 2>/dev/null || true)"
if [ -n "$pids" ]; then
    if [ "$WE_INSTALLED" = 1 ]; then
        run "סגירת תהליכי Claude Code פתוחים" kill $pids
        [ "$DRY_RUN" = 0 ] && sleep 2
    else
        say "Claude Code עדיין פתוח. סגור את החלון שלו ואז הרץ את cleanup.sh שוב." yellow WARN
    fi
fi

# 2. Log out the official way ----------------------------------------------
if [ -x "$CLAUDE_BIN" ] && [ -d "$CONFIG_DIR" ]; then
    do_logout() { CLAUDE_CONFIG_DIR="$CONFIG_DIR" "$CLAUDE_BIN" auth logout 2>&1 | tee -a "$LOG_FILE"; }
    run "ניתוק מהחשבון: claude auth logout" do_logout
else
    say "אין התקנה או config של הסשן. מדלג על הניתוק."
fi

# 3. Keychain: only Claude Code items that are new since setup -------------
if [ "$HAVE_STATE" = 1 ]; then
    new_items="$(claude_keychain_services | while IFS= read -r s; do
        grep -qxF "keychain|$s" "$STATE_FILE" || echo "$s"; done)"
    if [ -n "$new_items" ]; then
        say "פריטי Claude Code חדשים ב-Keychain:" yellow
        printf '%s\n' "$new_items"
        if confirm "למחוק אותם?"; then
            printf '%s\n' "$new_items" | while IFS= read -r s; do
                # A service can hold several items; delete until none is left (max 10).
                i=0
                while [ $i -lt 10 ] && security find-generic-password -s "$s" >/dev/null 2>&1; do
                    run "מחיקת '$s' מה-Keychain" security delete-generic-password -s "$s"
                    [ "$DRY_RUN" = 1 ] && break
                    i=$((i + 1))
                done
            done
        fi
    fi
fi

# 4. Session data ----------------------------------------------------------
[ -d "$CONFIG_DIR" ] && run "מחיקת $CONFIG_DIR" rm -rf "$CONFIG_DIR"

# 5. Program files and other fixed paths -----------------------------------
for p in "${OWNED_PATHS[@]}"; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    e="$(existed "$p")"
    if [ "$e" = 0 ]; then
        run "מחיקת $p" rm -rf "$p"
    elif [ "$p" = "$TMP_ROOT" ]; then
        for t in "${OWN_TMP_DIRS[@]}"; do
            [ -d "$t" ] && run "מחיקת $t" rm -rf "$t"
        done
        say "$p היה קיים לפני הביקור. נמחקות רק תיקיות הסשן שלנו בתוכו." yellow WARN
    elif [ "$p" = "$CLI_CACHE" ]; then
        for t in "${OWN_CACHE_DIRS[@]}"; do
            [ -d "$t" ] && run "מחיקת $t" rm -rf "$t"
        done
        say "$p היה קיים לפני הביקור. נמחקות רק תיקיות הסשן שלנו בתוכו." yellow WARN
    else
        say "$p היה קיים לפני הביקור, או שאין עליו מידע. לא נגעתי." yellow WARN
    fi
done
for v in ${NEW_VERSION_DIRS[@]+"${NEW_VERSION_DIRS[@]}"}; do
    { [ -e "$v" ] || [ -L "$v" ]; } && run "מחיקת $v, שנוספה בביקור" rm -rf "$v"
done
for d in "${PARENT_DIRS[@]}"; do
    [ -d "$d" ] || continue
    [ "$(existed "$d")" = 0 ] || continue
    if [ -z "$(ls -A "$d")" ]; then
        run "מחיקת התיקייה הריקה $d" rmdir "$d"
    else
        say "$d נוצרה בביקור אבל יש בה קבצים אחרים. לא נגעתי." yellow WARN
    fi
done

# 6. Verification ----------------------------------------------------------
echo
if [ "$DRY_RUN" = 1 ]; then say "=== בדיקה: המצב הנוכחי, כי DryRun לא מחק כלום ===" white
else say "=== בדיקה ===" white; fi
ALL_GOOD=1
check() {  # check <0|1 ok> <text>
    if [ "$1" = 1 ]; then say "✅ $2" green; else say "❌ $2" red ERROR; ALL_GOOD=0; fi
}
gone() { if [ -e "$1" ] || [ -L "$1" ]; then echo 0; else echo 1; fi; }

check "$(gone "$CONFIG_DIR")" "נתוני הסשן נמחקו: $CONFIG_DIR"
for p in "${OWNED_PATHS[@]}" "${PARENT_DIRS[@]}"; do
    if [ "$(existed "$p")" = 0 ]; then
        check "$(gone "$p")" "$p"
    elif [ -e "$p" ]; then
        say "ℹ️ $p - נשאר: היה קיים לפני הביקור או שאין עליו מידע"
    fi
done
for t in "${OWN_TMP_DIRS[@]}" "${OWN_CACHE_DIRS[@]}"; do check "$(gone "$t")" "$t"; done
for v in ${NEW_VERSION_DIRS[@]+"${NEW_VERSION_DIRS[@]}"}; do check "$(gone "$v")" "$v"; done
if [ "$HAVE_STATE" = 1 ] && [ "$(grep '^pre|claude|' "$STATE_FILE" | cut -d'|' -f3)" = 0 ]; then
    hash -r 2>/dev/null
    if command -v claude >/dev/null 2>&1; then check 0 "claude לא נמצא ב-PATH: $(command -v claude)"
    else check 1 "claude לא נמצא ב-PATH"; fi
fi
if [ "$HAVE_STATE" = 1 ]; then
    left="$(claude_keychain_services | while IFS= read -r s; do grep -qxF "keychain|$s" "$STATE_FILE" || echo "$s"; done)"
    if [ -z "$left" ]; then check 1 "אין פריטי Claude Code חדשים ב-Keychain"; else check 0 "נשארו פריטים ב-Keychain: $left"; fi
    # Shell startup files: report only, never edit the client's files.
    grep '^rc|' "$STATE_FILE" | while IFS='|' read -r _ f h; do
        if [ "$(file_hash "$f")" != "$h" ]; then
            say "⚠️ $f השתנה מאז תחילת הביקור. לא נגעתי. כדאי לבדוק אותו ידנית." yellow WARN
        fi
    done
fi

# 7. Remove ~/ClaudeSupport ------------------------------------------------
echo
say "הלוג המלא מוצג למעלה. מוחק עכשיו את $SUPPORT_ROOT כולה, כולל הלוג." white
if [ -d "$SUPPORT_ROOT" ]; then
    if [ "$DRY_RUN" = 1 ]; then say "[DryRun] מחיקת $SUPPORT_ROOT" cyan
    else rm -rf "$SUPPORT_ROOT"; fi
fi
if [ "$DRY_RUN" = 0 ]; then
    if [ -e "$SUPPORT_ROOT" ]; then printf '\033[31m❌ %s לא נמחקה\033[0m\n' "$SUPPORT_ROOT"; ALL_GOOD=0
    else printf '\033[32m✅ %s נמחקה\033[0m\n' "$SUPPORT_ROOT"; fi
fi

echo
printf '\033[33m%s\033[0m\n' "חשוב: מהטלפון, נתק סשנים פעילים בהגדרות החשבון ב-claude.ai. בנוסף, ודא שלא נשאר פתוח חלון פרטי בדפדפן."
if [ "$DRY_RUN" = 0 ]; then
    if [ "$ALL_GOOD" = 1 ]; then printf '\033[32m%s\033[0m\n' "הניקוי הושלם בהצלחה."
    else printf '\033[31m%s\033[0m\n' "הניקוי הסתיים עם בעיות. בדוק את השורות המסומנות ב-❌."; fi
fi
