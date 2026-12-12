#!/bin/bash
# Prepares a Mac for a temporary Claude Code support session.
#
# Run:   bash setup.sh            (dry run: bash setup.sh --dry-run)
#   1. Warns that macOS has no restore point and suggests a manual backup.
#   2. Records the starting state in ~/ClaudeSupport/state.txt.
#   3. Installs Claude Code with the official native installer.
#   4. Writes a launcher that keeps ALL Claude data in ~/ClaudeSupport/config
#      (CLAUDE_CONFIG_DIR), so the client's own ~/.claude is never touched.
#   5. Logs in (private browser window when possible) and starts Claude Code
#      in ~/ClaudeSupport/work.
# Safe to run twice: the first run's state is kept and finished steps are skipped.
# Uses only tools built into macOS; compatible with the system bash 3.2.

set -u

DRY_RUN=0
LOGIN_EMAIL=""
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --email=*) LOGIN_EMAIL="${arg#--email=}" ;;
        *) echo "Unknown option: $arg"; exit 2 ;;
    esac
done

# ---------------------------------------------------------------------------
# Fixed locations. Keep in sync with cleanup.sh.
# ---------------------------------------------------------------------------
SUPPORT_ROOT="$HOME/ClaudeSupport"
CONFIG_DIR="$SUPPORT_ROOT/config"
WORK_DIR="$SUPPORT_ROOT/work"
STATE_FILE="$SUPPORT_ROOT/state.txt"
LOG_FILE="$SUPPORT_ROOT/setup.log"
LAUNCHER="$SUPPORT_ROOT/claude-support.sh"
BROWSER_SHIM="$SUPPORT_ROOT/open-private.sh"
CLAUDE_BIN="$HOME/.local/bin/claude"
INSTALLER_URL="https://claude.ai/install.sh"
TMP_ROOT="/private/tmp/claude-$(id -u)"

TRACKED_PATHS=(
    "$HOME/.local/bin/claude"
    "$HOME/.local/share/claude"
    "$HOME/.local/state/claude"
    "$HOME/.cache/claude"
    "$HOME/.claude"
    "$HOME/.claude.json"
    "$TMP_ROOT"
    "$HOME/Library/Caches/claude-cli-nodejs"
    "$HOME/.npm"
    "$HOME/.local/bin"
    "$HOME/.local/share"
    "$HOME/.local/state"
    "$HOME/.local"
    "$HOME/.cache"
)
RC_FILES=(".zshrc" ".zprofile" ".bashrc" ".bash_profile" ".profile")

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
log() {
    [ "$DRY_RUN" = 1 ] && return 0
    [ -d "$SUPPORT_ROOT" ] || return 0
    printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "${2:-INFO}" "$1" >> "$LOG_FILE"
}

say() {
    # say "text" [color: red|green|yellow|cyan|white] [level]
    local c=""
    case "${2:-}" in
        red) c='\033[31m' ;; green) c='\033[32m' ;; yellow) c='\033[33m' ;;
        cyan) c='\033[36m' ;; white) c='\033[1m' ;;
    esac
    printf "${c}%s\033[0m\n" "$1"
    log "$1" "${3:-INFO}"
}

# run "description" command args...
run() {
    local desc="$1"; shift
    if [ "$DRY_RUN" = 1 ]; then say "[DryRun] $desc" cyan; return 0; fi
    log "STEP: $desc"
    "$@"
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
    # Service names of Claude Code items in the login keychain (attributes only, no secrets).
    security dump-keychain 2>/dev/null |
        sed -n 's/^.*"svce"<blob>="\(Claude Code[^"]*\)".*$/\1/p' | sort -u
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
echo
say "=== הכנת המחשב לסשן תמיכה עם Claude Code ===" white
[ "$DRY_RUN" = 1 ] && say "מצב DryRun: רק מציג מה ייעשה, בלי לשנות כלום." cyan

if [ "$(id -u)" = 0 ]; then
    say "אל תריץ עם sudo. הפעל: bash setup.sh" red ERROR
    exit 1
fi

# 1. No restore point on macOS ---------------------------------------------
say "שים לב: ב-Mac אין נקודת שחזור. אם התיקון עלול לגעת בקבצים חשובים, גבה אותם ידנית לפני שמתחילים, למשל לדיסק חיצוני." yellow WARN
if [ ! -f "$STATE_FILE" ] && [ "$DRY_RUN" = 0 ]; then
    confirm "להמשיך?" || exit 1
fi

# 2. Folders ---------------------------------------------------------------
for d in "$SUPPORT_ROOT" "$CONFIG_DIR" "$WORK_DIR"; do
    [ -d "$d" ] || run "יצירת התיקייה $d" mkdir -p "$d"
done
say "לוג: $LOG_FILE"

# 3. Starting state, only on the first run ---------------------------------
write_state() {
    {
        echo "created_at|$(date '+%Y-%m-%dT%H:%M:%S')"
        echo "user|$(id -un)"
        echo "home|$HOME"
        if command -v git >/dev/null 2>&1; then echo "pre|git|1"; else echo "pre|git|0"; fi
        if command -v node >/dev/null 2>&1; then echo "pre|node|1"; else echo "pre|node|0"; fi
        if command -v claude >/dev/null 2>&1 || [ -e "$CLAUDE_BIN" ]; then echo "pre|claude|1"; else echo "pre|claude|0"; fi
        for p in "${TRACKED_PATHS[@]}"; do
            if [ -e "$p" ] || [ -L "$p" ]; then echo "existed|$p|1"; else echo "existed|$p|0"; fi
        done
        # Left over from an earlier, removed install; cleanup deletes only versions not listed here.
        echo "versions_recorded|1"
        if [ -d "$HOME/.local/share/claude/versions" ]; then
            for v in "$HOME/.local/share/claude/versions"/* "$HOME/.local/share/claude/versions"/.[!.]*; do
                [ -e "$v" ] || [ -L "$v" ] || continue
                echo "version|$(basename "$v")"
            done
        fi
        for f in "${RC_FILES[@]}"; do echo "rc|$HOME/$f|$(file_hash "$HOME/$f")"; done
        claude_keychain_services | while IFS= read -r s; do echo "keychain|$s"; done
    } > "$STATE_FILE"
}
if [ -f "$STATE_FILE" ]; then
    say "נמצא state מהרצה קודמת. שומר עליו בלי לשנות." yellow
else
    run "רישום מצב התחלתי ל-$STATE_FILE" write_state
fi
if [ -f "$STATE_FILE" ]; then
    say "מצב לפני הביקור: $(grep '^pre|' "$STATE_FILE" | cut -d'|' -f2,3 | tr '\n' ' ')"
fi

# 4. Install Claude Code ---------------------------------------------------
export CLAUDE_CONFIG_DIR="$CONFIG_DIR"
install_claude() {
    curl -fsSL "$INSTALLER_URL" | bash 2>&1 | tee -a "$LOG_FILE"
    if [ ! -x "$CLAUDE_BIN" ]; then
        say "ההתקנה הסתיימה אבל $CLAUDE_BIN לא נמצא." red ERROR
        exit 1
    fi
    echo "installed_claude|1" >> "$STATE_FILE"
}
if [ -x "$CLAUDE_BIN" ]; then
    say "Claude Code כבר מותקן ב-$CLAUDE_BIN. לא מתקין מחדש."
else
    say "מתקין את Claude Code עם ה-installer הרשמי. זה יכול לקחת דקה..." white
    run "הרצת $INSTALLER_URL" install_claude
    [ "$DRY_RUN" = 0 ] && say "Claude Code הותקן." green
fi

# 5. Launcher and private-window browser shim ------------------------------
write_launcher() {
    cat > "$LAUNCHER" <<EOF
#!/bin/bash
# Generated by setup.sh. Starts Claude Code with all its data kept in $CONFIG_DIR.
export CLAUDE_CONFIG_DIR="$CONFIG_DIR"
export BROWSER="$BROWSER_SHIM"
export DISABLE_AUTOUPDATER=1
export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
# Keep the account's claude.ai connectors (Gmail, Drive, ...) out of a client's computer.
export ENABLE_CLAUDEAI_MCP_SERVERS=false
cd "$WORK_DIR" || exit 1
exec "$CLAUDE_BIN" "\$@"
EOF
    cat > "$BROWSER_SHIM" <<'EOF'
#!/bin/bash
# Generated by setup.sh. Opens the login page in a private window when the browser supports it.
# Safari cannot be opened in private mode from the command line, so then nothing opens
# and the link is copied by hand into a private Safari window (Cmd+Shift+N).
url="$1"
if [ -d "/Applications/Google Chrome.app" ]; then
    open -na "Google Chrome" --args --incognito "$url"
elif [ -d "/Applications/Microsoft Edge.app" ]; then
    open -na "Microsoft Edge" --args --inprivate "$url"
elif [ -d "/Applications/Firefox.app" ]; then
    open -na "Firefox" --args -private-window "$url"
fi
exit 0
EOF
    chmod 700 "$LAUNCHER" "$BROWSER_SHIM"
}
run "כתיבת קובץ ההפעלה $LAUNCHER" write_launcher

# Session rules, as project files in the work folder (deleted with ~/ClaudeSupport).
# Same rules as the Windows kit; recent versions start in "auto" permission mode, so the
# project settings force prompting for every command, and claude.ai connectors stay off.
write_session_rules() {
    mkdir -p "$WORK_DIR/.claude"
    cat > "$WORK_DIR/CLAUDE.md" <<EOF
# Support session on a client's computer

- This terminal may not display Hebrew correctly (right-to-left).
  Always reply in English, even when the user writes in Hebrew.
  Hebrew file names and file contents are fine to read and work with.
- This is someone else's computer. Change only what the user asks for, explain
  each command before running it, and never delete user files without asking.
- Before changing or deleting a file, copy it to $SUPPORT_ROOT/backup first
  (keep the original name; add a number if it exists) and say where the copy is.
  Note: $SUPPORT_ROOT is deleted at the end of the visit, so if the client
  should keep a backup, say so before the visit ends.
- Never install, uninstall or update software, and never change system settings,
  without asking first.
- Prefer tools that come with macOS over downloading new ones.
EOF
    printf '%s\n' '{ "permissions": { "defaultMode": "default" }, "disableClaudeAiConnectors": true }' \
        > "$WORK_DIR/.claude/settings.json"
}
run "כתיבת הנחיות הסשן ב-$WORK_DIR" write_session_rules

# Session-wide settings in the isolated config folder: read-only tools without a prompt,
# and Itamar's mods (kit/mods/local-mods), copied next to the session. Same as Windows.
KIT_MODS="$(cd "$(dirname "$0")/.." && pwd)/mods/local-mods"
SESSION_MODS="$SUPPORT_ROOT/mods/local-mods"
write_user_settings() {
    local plugins=""
    if [ -f "$KIT_MODS/.claude-plugin/marketplace.json" ]; then
        if [ ! -d "$SESSION_MODS" ]; then mkdir -p "$SUPPORT_ROOT/mods" && cp -R "$KIT_MODS" "$SESSION_MODS"; fi
        plugins=$(cat <<EOF
,
  "extraKnownMarketplaces": { "local-mods": { "source": { "source": "directory", "path": "$SESSION_MODS" } } },
  "enabledPlugins": { "usage-bars@local-mods": true, "token-ledger@local-mods": true }
EOF
)
    fi
    # Replaces the installer's one-key file ({"autoUpdatesChannel": ...}); updates are off anyway.
    printf '{\n  "permissions": { "allow": ["Read", "Glob", "Grep"] }%s\n}\n' "$plugins" > "$CONFIG_DIR/settings.json"
}
run "כתיבת הגדרות הסשן ב-$CONFIG_DIR/settings.json" write_user_settings

# 6. Login -----------------------------------------------------------------
logged_in() { "$LAUNCHER" auth status >/dev/null 2>&1; }

if [ "$DRY_RUN" = 1 ]; then
    say "[DryRun] התחברות: claude auth login, דרך חלון פרטי" cyan
elif logged_in; then
    say "כבר מחובר לחשבון." green
else
    echo
    say "=== התחברות ===" white
    say "1. אם מותקן Chrome, Edge או Firefox, ייפתח חלון פרטי עם דף ההתחברות." white
    say "   אחרת: העתק את הקישור שיופיע למטה, פתח חלון פרטי ב-Safari עם Cmd+Shift+N, והדבק בו." white
    say "2. התחבר עם אימייל, לא עם Google, כדי שסיסמה לא תוקלד במחשב הזה." yellow
    say "3. פתח בטלפון את המייל מ-Claude ולחץ על הקישור. יופיע קוד בן 6 ספרות. הקלד אותו בדף ההתחברות." white
    say "4. לחץ Authorize, וסגור את החלון הפרטי." white
    echo
    log "STEP: claude auth login"
    if [ -n "$LOGIN_EMAIL" ]; then "$LAUNCHER" auth login --email "$LOGIN_EMAIL"; else "$LAUNCHER" auth login; fi
    if ! logged_in; then
        say "ההתחברות לא הושלמה. אפשר להריץ את setup.sh שוב, והוא ימשיך מהשלב הזה." red ERROR
        exit 1
    fi
    say "מחובר." green
fi

# 7. Start Claude Code -----------------------------------------------------
echo
say "=== מוכן ===" green
say "Claude Code עובד מתוך $WORK_DIR. כל הנתונים שלו נשמרים ב-$CONFIG_DIR." white
say "לא להפעיל עם הדגל --dangerously-skip-permissions. מאשרים כל פקודה בנפרד." yellow
say "בסוף הביקור: bash cleanup.sh" white
say "כדי לפתוח שוב את Claude Code: $LAUNCHER" white
log "setup finished, starting Claude Code"
[ "$DRY_RUN" = 1 ] && { say "[DryRun] הפעלת Claude Code" cyan; exit 0; }
exec "$LAUNCHER"
