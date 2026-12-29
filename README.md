# ערכת Claude Code לביקורי תמיכה

סקריפט אחד, בכתובת אחת, לכל מה שמתקינים במחשב של לקוח: `itamarkeren.co.il/k`. כשהוא נפתח מופיע חלון "מה להתקין?", ומסמנים:

| | מה מותקן | אחרי הביקור |
|---|---|---|
| סיוע עם Claude | Claude Code זמני, מחובר לחשבון שלי | נמחק בניקוי |
| RustDesk | הגרסה האחרונה מ-GitHub | נשאר |
| תוכנת התמיכה של איתמר | הגרסה האחרונה שפורסמה מ-`support-hub` | נשארת |

- אחרי "התקן", כל מה שסומן יורד במקביל. קודם מוגדר Claude (כולל ההתחברות וההפעלה), אחריו מותקן RustDesk, ואחריו תוכנת התמיכה. אם Claude נכשל, השתיים האחרות מותקנות בכל זאת.
- ההתקנה של Claude מתחילה ברקע בזמן השאלות ונקודת השחזור. היא כותבת רק לתיקיית המשתמש, וה-cleanup מוחק אותה.
- תוכנה שכבר מותקנת: מופיעה הגרסה שלה, וסימון מעדכן אותה אם יש חדשה יותר.
- כשמסמנים רק תוכנות בלי Claude, אין שאלות על הלקוח, אין נקודת שחזור ואין צורך בניקוי: הסקריפט מוחק אחריו את מה שהוריד. בתיקיית ההורדות נשאר רק הקובץ `ClaudeSupport.cmd`.
- המתקין של תוכנת התמיכה נפתח עם המסכים שלו, כי הוא שואל אם להפעיל אותה עם Windows.
- קובץ ההתקנה של תוכנת התמיכה יושב ב-releases של `claude-client-kit`, כי `support-hub` פרטי. מפרסמים גרסה בהעלאת `version` ב-`package.json` של `support-hub` ומיזוג ל-`main`.
- במק אין תפריט: `mac/setup.sh` מתקין רק את Claude.

## שימוש

| | Windows | Mac |
|---|---|---|
| התחלה | לחיצה כפולה על `windows\setup.cmd` (בלי "הפעל כמנהל") | `bash mac/setup.sh` |
| סיום | לחיצה כפולה על `windows\cleanup.cmd` | `bash mac/cleanup.sh` |
| ניסיון בלי שינויים | `setup.cmd -DryRun`, `cleanup.cmd -DryRun` | `--dry-run` |
| פתיחה מחדש באמצע | `setup.cmd` שוב (מדלג על מה שכבר נעשה) או `C:\ClaudeSupport\claude-support.cmd` | `~/ClaudeSupport/claude-support.sh` |
| התקנה בלי USB (מומלץ) | בדפדפן במחשב של הלקוח: `itamarkeren.co.il/k`. יורד `ClaudeSupport.cmd` (עותק של `install-latest.cmd`, באתר: `website-playbook/site/public/k`, ענף `main`). פותחים אותו; אם Windows מזהיר: "מידע נוסף" ← "הפעל בכל זאת". כששמים גרסה חדשה של `install-latest.cmd`, להעתיק גם לאתר | |
| גיבוי, אם הכתובת חסומה או שאי אפשר להוריד קובץ. אותו סקריפט ואותו תפריט | בחלון "הפעלה" (Win+R): `powershell iex(curl.exe -sL itamark87.github.io/claude-client-kit/k\|out-string)`. לא בחלון PowerShell פתוח: שם השורה מתפרשת אחרת. `curl.exe` ולא `irm`, כי ב-Windows 10 ישן `irm` נכשל בחיבור ל-GitHub (TLS 1.0) | |

אפשרות: `setup.cmd -LoginEmail you@example.com` (או `--email=` במק) ממלא מראש את האימייל בדף ההתחברות. `setup.cmd -Apps RustDesk,SupportHub` מתקין בלי להציג את התפריט.

עדיף להריץ מ-USB. אם הערכה הועתקה לדיסק של הלקוח, צריך למחוק אותה ידנית בסוף. ההתקנה בשורה אחת מורידה את הערכה ל-`C:\ClaudeSupport\kit`, ו-cleanup מוחק אותה.

ההתקנה בשורה אחת מורידה מה-repo הציבורי `itamark87/claude-client-kit`, שמכיל רק את התיקייה הזאת. אחרי כל שינוי בערכה: commit, ואז `bash publish-kit.sh` מתיקיית ה-repo הפרטי.

## מצב Remote Control (ברירת המחדל ב-Windows)

הלקוח לא רואה את השיחה. אני מנהל אותה מ-claude.ai/code או מאפליקציית Claude, ובמחשב של הלקוח רץ רק Remote Control, בחלון מוסתר. `setup.cmd -Local` מחזיר את המצב הישן, שבו השיחה רצה בחלון על המסך.

- setup שואל את שם הלקוח, אם לענות בעברית, ואם יש ללקוח פרויקט ב-claude.ai. הרצה חוזרת של `setup.cmd` מציגה או מסתירה את החלון. כדי לקבל את התפריט כש-Claude כבר פועל, פותחים שוב את הקובץ מ-`itamarkeren.co.il/k`, או מריצים `setup.cmd -Menu`.
  - בלי פרויקט: נפתח סשן בשם "<שם> - dd.MM.yyyy", ועובדים בו מ-claude.ai/code.
  - עם פרויקט: לא נפתח סשן (`--no-create-session-in-dir`). בפרויקט כותבים מה צריך לתקן.
- פרויקט ללקוח חדש: יוצרים אותו ב-claude.ai/code ומדביקים בהוראות שלו את הטקסט הזה, אותו טקסט לכל הלקוחות:

  ```
  All work for this client runs on the computer that has the folder C:\ClaudeSupport\work (connected through Remote Control). Open every thread there, never in the cloud or on another computer. First check with hostname that the folder exists on that computer.
  Keep a section "Client notes" at the end of these instructions: after each piece of work, add what was done, what is left, and anything worth knowing next time.
  ```
- Remote Control רץ במצב שרת (`--spawn same-dir --capacity 3`), עם `remote-settings.json` שמעביר לכל סשן שהוא פותח את כללי הבידוד ואת החסימות.
- **פרויקט לכל לקוח ב-claude.ai:** ההערות על הלקוח נשמרות בתיאור או בהוראות של הפרויקט, ולא במחשב שלו. thread שנפתח מהפרויקט רץ במחשב של הלקוח דרך Remote Control, ומקבל את תיאור הפרויקט.
- thread מפרויקט רץ ב-auto mode. את זה קובע claude.ai, לא הערכה. פקודות מחיקה נפוצות (`Remove-Item` וקיצוריו, `del`, `rd`, `cmd /c del`) תמיד עוצרות לאישור, גם ב-auto mode. ה-thread עצמו לא רואה את חלון האישור, ולכן לא לסמוך על הדיווח שלו בשאלה אם נעצר.
- **בתיבת האישור של התיקייה לא כתוב שם המחשב.** אם Remote Control אצל הלקוח לא מחובר, ה-thread יכול לרוץ על המחשב שלי. לאשר רק כשהתיקייה היא `C:\ClaudeSupport\work`, ותמיד "Allow once".
- Remote Control לא עובד עם `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`, ודוחה threads מפרויקט כשמוגדר `DISABLE_TELEMETRY` או `DO_NOT_TRACK`. לכן כבוי רק `DISABLE_ERROR_REPORTING`.
- RustDesk (אם סומן בתפריט) נשאר, לגישה מרחוק בביקורים הבאים. cleanup מוחק רק את קובץ ההתקנה שלו.

### מה setup עושה
1. **Windows:** נקודת שחזור, בתהליך נפרד עם אישור UAC אחד. אם הגנת המערכת כבויה, הסקריפט שואל אם להפעיל אותה. אם כבר נוצרה נקודה ב-24 השעות האחרונות, הוא מציג אזהרה עם תאריך הנקודה הקיימת. **Mac:** אזהרה והמלצה לגבות ידנית.
2. רישום מצב התחלתי ב-`state.json` / `state.txt`: Git, Node ו-Claude שהיו מותקנים, אילו מהנתיבים במעקב כבר היו קיימים, ה-PATH של המשתמש, פריטי Credential Manager / Keychain, וב-Mac גם hash של קבצי ה-rc. בהרצה חוזרת הקובץ **לא** נדרס.
3. התקנה עם ה-installer הרשמי (ברקע, מיד אחרי רישום המצב ההתחלתי), אלא אם כבר קיים `~\.local\bin\claude.exe`.
4. יצירת קובץ הפעלה שמגדיר `CLAUDE_CONFIG_DIR=C:\ClaudeSupport\config`. כך כל ה-credentials, ההיסטוריה וה-`.claude.json` נשמרים בתיקייה שלנו, ולא בתיקיית הבית של הלקוח. בנוסף הוא מגדיר `DISABLE_AUTOUPDATER=1`, ‏`DISABLE_ERROR_REPORTING=1` ו-`ENABLE_CLAUDEAI_MCP_SERVERS=false`. האחרון מונע מהחיבורים של החשבון, כמו Gmail ו-Drive, להיטען במחשב של הלקוח.
5. כתיבת הנחיות לסשן בתיקיית `work`:
   - `CLAUDE.md`: לענות באנגלית (או בעברית במצב Remote Control); לגבות קובץ ל-`C:\ClaudeSupport\backup` לפני שינוי; לעצור ולחכות ל"כן" ברור לפני מחיקה, התקנה, שינוי הגדרות מערכת, משתמשים או סיסמאות, ונגיעה בקבצים של הלקוח מעבר למה שהתבקש; להעדיף כלים מובנים.
   - `.claude\settings.json`: מצב הרשאות `default`, כלומר אישור לכל פקודה, ו-`disableClaudeAiConnectors`.
   - `CLAUDE.md` מסביר ל-Claude איך להריץ פקודה שדורשת מנהל: `Start-Process -Verb RunAs`, עם אישור UAC על המסך, כשהפלט נכתב לקובץ שהוא קורא ומוחק.
   - `config\settings.json`, ממוזג לקובץ שה-installer כותב: הכלים `Read`, ‏`Glob` ו-`Grep` מאושרים מראש בכל המחשב. כל שינוי וכל פקודת PowerShell, גם פקודה שרק קוראת, עדיין דורשים אישור. בנוסף, ה-mods מ-`mods\local-mods`, ‏`usage-bars` ו-`token-ledger`, מועתקים ל-`C:\ClaudeSupport\mods` ונטענים אוטומטית. להוספת mod: מעתיקים אותו ל-`mods\local-mods` ורושמים אותו ב-`marketplace.json`.
   - באותו קובץ: חסימות (`deny`) לכלים שרואים את החשבון כולו, כמו הסשנים האחרים שלי, משימות מתוזמנות ו-artifacts; אישור חובה (`ask`) לפקודות מחיקה; ו-`skillOverrides` שמכבה את ה-plugins וה-skills האישיים שהעליתי לחשבון. כשמעלים plugin או skill אישי חדש, מוסיפים את השם שלו ל-`$HiddenAccountSkills` ב-`setup.ps1`.
6. התחברות עם `claude auth login`. הדפדפן נפתח בחלון InPrivate, דרך משתנה `BROWSER` שמצביע על סקריפט קטן. מכניסים אימייל, פותחים את הקישור מהמייל **בטלפון**, ומקלידים במחשב את הקוד בן 6 הספרות שמופיע בטלפון.
7. הפעלת Claude Code מתוך `C:\ClaudeSupport\work`, ב-Windows Terminal אם הוא קיים.

הודעות ההתקדמות בחלון השחור כתובות באנגלית, כי הקונסול של Windows לא מציג עברית מימין לשמאל. כל מה שדורש פעולה מוצג בחלון קופץ בעברית. setup עוצר אם יש פחות מ-1GB פנוי, חוץ מהרצה חוזרת כש-Claude כבר מותקן, ומדלג על נקודת השחזור אם יש פחות מ-2GB.

### מה cleanup עושה
1. סוגר תהליכי Claude שרצים מההתקנה שלנו.
2. מריץ `claude auth logout`.
3. מוחק את `config`, שבה נמצאים ה-credentials, התמלילים וההיסטוריה.
4. מוחק רק נתיבים מהרשימה הקבועה בראש הסקריפט, ורק כאלה שלא היו קיימים לפני הביקור. תיקיות אב נמחקות רק אם הן ריקות. נתיב שאין עליו מידע לא נמחק. חריג אחד: אם `.local\share\claude\versions` נשארה מהתקנה קודמת שהוסרה, וה-installer שלנו הוסיף לה גרסה, נמחקות רק הגרסאות שלא היו בה לפני הביקור. setup רושם אותן ב-`versionsBefore` (במק: שורות `version|`). זה קורה רק אם אנחנו התקנו את Claude בביקור.
5. מסיר מה-PATH רק רשומת `.local\bin` שנוספה בביקור, ושומר על סוג הערך ברג'יסטרי. מוחק פריטי Credential Manager / Keychain רק אם הם חדשים, ורק אחרי אישור.
6. בודק כל נתיב ומציג ✅ או ❌, בודק ש-`claude` לא נמצא ב-PATH, ואז מוחק את `C:\ClaudeSupport`. הסיכום מוצג גם בחלון.

## עובדות מהתיעוד הרשמי (נבדק 2026-10-29)

1. **שיטת התקנה:** ה-installer הרשמי מומלץ: `irm https://claude.ai/install.ps1 | iex` או `curl -fsSL https://claude.ai/install.sh | bash`. הוא לא צריך Admin ולא צריך Node, ומתעדכן ברקע. חלופות: WinGet (`Anthropic.ClaudeCode`), Homebrew (`claude-code`), npm (דורש Node 22+). הסרה של התקנה native: מחיקת `~/.local/bin/claude[.exe]` ו-`~/.local/share/claude`. מקור: [setup](https://code.claude.com/docs/en/setup)
2. **Git for Windows:** אופציונלי. בלעדיו Claude Code מריץ פקודות דרך כלי PowerShell. לכן הערכה **לא מתקינה Git**. מקור: [setup – native Windows](https://code.claude.com/docs/en/setup#install-on-native-windows)
3. **מיקומי נתונים:**
   - `~/.claude/`: transcripts, ‏`history.jsonl`, ‏file-history, ‏cache, ‏debug, וב-Windows/Linux גם `.credentials.json`. מקור: [claude-directory](https://code.claude.com/docs/en/claude-directory)
   - `~/.claude.json`: מצב האפליקציה ופרטי החשבון. עם `CLAUDE_CONFIG_DIR` שני הנתיבים האלה עוברים לתיקייה שהוגדרה. מקור: [claude-directory](https://code.claude.com/docs/en/claude-directory)
   - קבצים שה-installer כותב (מתועד ל-macOS/Linux): `~/.claude/downloads/`, ‏`~/.local/bin/`, ‏`~/.local/share/claude/`, ‏`~/.local/state/claude/`, ‏`~/.cache/claude/`. מקור: [troubleshoot-install – directory permissions](https://code.claude.com/docs/en/troubleshoot-install)
   - תיקייה זמנית (scratchpad ותמונות): `%TEMP%\claude\<project>\` ב-Windows, ו-`/private/tmp/claude-<uid>/<project>/` במק. `<project>` הוא נתיב העבודה, כשכל תו שאינו אות או ספרה מוחלף ב-`-`. מקור: [claude-directory – scratchpad](https://code.claude.com/docs/en/claude-directory)
   - credentials: ב-Windows בקובץ `.credentials.json` בלבד, **בלי Credential Manager**. במק ב-Keychain, ואם ה-Keychain דוחה את הכתיבה, הם נשמרים ב-`.credentials.json`. עם `CLAUDE_CONFIG_DIR` פריט ה-Keychain "מקושר לתיקייה". מקור: [authentication – credential management](https://code.claude.com/docs/en/authentication#credential-management)
4. **ניתוק:** `claude auth logout` רץ מהשורה, בלי אינטראקציה. לפי התיעוד, ניתוק "מסיר את כל ה-credentials השמורים". מקורות: [cli-reference](https://code.claude.com/docs/en/cli-reference), [troubleshoot-install](https://code.claude.com/docs/en/troubleshoot-install)
5. **התחברות:** `claude auth login` מדפיס קישור. אם הדפדפן לא חוזר ל-localhost, הדף מציג קוד שמדביקים בטרמינל. התחברות מהטלפון אפשרית, אבל מחייבת להעביר את הקישור הארוך לטלפון ואת הקוד חזרה, ולכן נבחרה התחברות בחלון InPrivate עם אימייל וקוד חד-פעמי. מקור: [troubleshoot-install – OAuth login](https://code.claude.com/docs/en/troubleshoot-install)

### לא ברור מהתיעוד
- **שם פריט ה-Keychain במק** לא מתועד. מקורות צד שלישי מציינים `Claude Code-credentials`, ועם `CLAUDE_CONFIG_DIR` השם כנראה שונה. לכן cleanup.sh לא מוחק לפי שם קבוע: הוא מוחק כל שירות שמתחיל ב-`Claude Code` ו**לא היה קיים לפני הביקור**, ורק אחרי אישור.
- **האם `auth logout` מבטל את ה-token גם בשרת** לא מצוין. לכן נשארה התזכורת לנתק סשנים ב-claude.ai.
- **קבצים שה-installer כותב ב-Windows** מעבר ל-`.local\bin` ו-`.local\share\claude` לא מתועדים. בהרצת הניסיון נמצאו גם `.cache\claude`, ‏`claude-cli-nodejs`, וקבצי npm. כולם ברשימות הניקוי.
- **האם Claude Code מכבד את משתנה `BROWSER` ב-Windows** לא מתועד. התיעוד מזכיר אותו רק ל-WSL. בהרצת הניסיון הוא כן כובד, וחלון InPrivate נפתח.
- **מסך ההתחברות של claude.ai** לא חלק מהתיעוד של Claude Code. בבדיקה: מכניסים אימייל, ומגיע מייל עם קישור. קישור שנפתח בדפדפן אחר מציג קוד בן 6 ספרות, ומקלידים אותו בדף ההתחברות.

## החלטות וסטיות מהתוכנית המקורית
- **setup רץ בלי הרשאות מנהל**, ורק נקודת השחזור רצה בתהליך מוגבה. התוכנית ביקשה "לבדוק שרץ כמנהל ולצאת", אבל אז גם Claude Code היה רץ כמנהל, וההתקנה הייתה עלולה להיכנס לפרופיל של מנהל אחר. הסקריפט מתריע אם הוא רץ מוגבה, ועוצר אם המשתמש שונה מהמחובר.
- **בידוד עם `CLAUDE_CONFIG_DIR`**: ה-`~/.claude` של הלקוח לא נפתח, גם אם יש לו Claude Code משלו.
- **בלי Git**: הוא לא נדרש. `state` עדיין רושם אם הוא היה קיים.
- **Credential Manager**: Claude לא משתמש בו לפי התיעוד. cleanup רק משווה למצב ההתחלתי ושואל לפני מחיקה.
- **הגבלת 24 השעות**: הסקריפט לא משנה את `SystemRestorePointCreationFrequency` ברג'יסטרי של הלקוח. הוא רק מתריע.
- אם הגנת המערכת הופעלה בביקור, היא **לא** מכובה בסוף, כדי שנקודת השחזור תישאר.

## הרצת ניסיון

### Windows: נבדק ב-VirtualBox, 31.10–1.11.2026
מכונה `windwsForTesting`: Windows 11 ‏26200, משתמש עם שם בעברית, Node.js מותקן, הרצת סקריפטים חסומה. שלושה סבבים של setup → סשן → cleanup. בכל סבב נשמרה רשימת כל הקבצים בפרופיל, ה-PATH, ה-Credential Manager והתוכנות המותקנות, לפני ואחרי, וההשוואה נעשתה ביניהן.

**תוצאה סופית:** אפס שאריות של Claude. ה-PATH, ה-Credential Manager ורשימת התוכנות זהים למצב ההתחלתי. ההבדלים היחידים הם קבצים של Windows עצמו: מטמון גרפי ועדכון של אפליקציה מובנית.

**מה עבד:**
- `setup.cmd` עוקף את חסימת הרצת הסקריפטים.
- חלון InPrivate נפתח מעצמו דרך `BROWSER`.
- ה-`.claude.json` וה-credentials נכתבו רק ל-`C:\ClaudeSupport\config`.
- Claude ענה באנגלית להודעה בעברית, ביקש אישור לכל פקודה וגיבה קובץ לפני שינוי.
- `/mcp` הראה שאין חיבורים.
- cleanup סגר תהליך Claude פתוח וניקה הכל.

**תקלות שנמצאו ותוקנו:**
1. דיסק כמעט מלא, 25MB פנויים: נקודת השחזור נתקעה בלי הגבלת זמן, וה-installer נכשל עם `ENOSPC` כשהיו 762MB. התיקון: בדיקת מקום בהתחלה, הגבלת זמן של 5 דקות לנקודת השחזור, ותהליך מוגבה שלא מציג שום חלון.
2. עברית בקונסול הוצגה כג'יבריש בגופן ברירת המחדל, והייתה מוצגת הפוכה גם בגופן תקין. התיקון: הודעות הקונסול באנגלית, החלונות הקופצים בעברית, ו-`CLAUDE.md` שמורה ל-Claude לענות באנגלית.
3. לחיצה בתוך הקונסול הכניסה אותו למצב "Select", שהקפיא את הסקריפט. התיקון: QuickEdit כבוי בחלון שלנו.
4. גרסאות חדשות של Claude Code נפתחות ב-auto mode, שמריץ פקודות בלי לשאול. התיקון: `defaultMode: default` בהגדרות הפרויקט.
5. החיבורים של החשבון, כמו Gmail ו-Drive, נטענו בסשן אצל הלקוח. התיקון: `ENABLE_CLAUDEAI_MCP_SERVERS=false` ו-`disableClaudeAiConnectors`.
6. `%TEMP%` של משתמש עם שם בעברית הוא נתיב מקוצר, למשל `C:\Users\860D~1\...`, ו-`Remove-Item` של PowerShell 5.1 נכשל עליו. התיקון: המרה לנתיב המלא בשני הסקריפטים.
7. מקומות שלא הופיעו בתיעוד:
   - `%LOCALAPPDATA%\claude-cli-nodejs\Cache\<project>`: לוגים של MCP.
   - `%LOCALAPPDATA%\npm-cache` ו-`%APPDATA%\npm`: נוצרים כי ה-installer מריץ npm כשיש Node.js.

   כולם נוספו לרשימות הניקוי, עם אותו כלל: נמחקים רק אם לא היו קיימים לפני הביקור.

**סבב רביעי, אחרי הוספת mods, אישור קריאה ופקודות מנהל:** שני ה-mods נטענו בלי שאלות. פקודת מנהל רצה עם UAC, והפלט נקרא ונמחק. setup שהורץ פעם שנייה דילג על כל מה שכבר נעשה. אחרי cleanup לא נשארה אף שארית. בסבב הזה נמצאו ותוקנו שתי בעיות:
- ה-installer כותב `config\settings.json` משלו, ולכן ההגדרות שלנו לא נכתבו. עכשיו הן ממוזגות לתוכו.
- ‏Windows Update מילא את הדיסק של המכונה. נקודת השחזור נתקעה, והגבלת הזמן של 5 דקות שחררה אותה כמתוכנן. ה-installer נכשל על חוסר מקום, אף שבבדיקה בהתחלה היה מספיק. אחרי שפיניתי מקום, הסבב עבר. במכונת הבדיקה Windows Update כבוי.

**סבב חמישי, 7.11.2026, במחשב ישן שבו Claude Code הוסר ידנית:** נשארו בו `.local\share\claude\versions` עם גרסאות ישנות, `state`, ‏`cache` ופרויקטים ב-`Temp\claude`. cleanup השאיר אותם כ-`[KEPT]`, כמתוכנן, אבל השאיר גם את הגרסה שה-installer שלנו הוסיף ל-`versions`, כ-200MB. התיקון: רישום `versionsBefore` ומחיקה של הגרסאות החדשות בלבד. בבדיקה הגרסה שנוספה נמחקה, והגרסה הישנה נשארה.

**הערות:**
- ההתחברות היא בקישור במייל, לא בקוד שמגיע במייל. כשהקישור נפתח בדפדפן אחר, למשל בטלפון, הוא מציג קוד בן 6 ספרות שמקלידים במחשב.
- החלון הקופץ עם הוראות ההתחברות לפעמים נפתח בלי פוקוס, מאחורי חלון הקונסול. תוקן ב-13.12.2026: חלונות ההודעה מקבלים עכשיו פוקוס גם כשחלון אחר פעיל.
- בכל סשן חדש Claude Code שואל על ערכת צבעים ועל אמון בתיקייה. זה תקין, כי ה-config חדש בכל פעם.
- ה-installer מציג אזהרה ש-`.local\bin` לא נמצא ב-PATH. זה מכוון, ואפשר להתעלם ממנה.

**סבב שישי, 9–11.12.2026, מצב Remote Control ופרויקט ללקוח:** thread מפרויקט ב-claude.ai רץ על מכונת הבדיקה, קיבל את תיאור הפרויקט, ולא יכול היה לראות את הסשנים האחרים בחשבון. פקודת מחיקה נעצרה לאישור גם ב-auto mode. אחרי cleanup ההבדלים היחידים מהמצב ההתחלתי הם RustDesk, שנשאר בכוונה, וקבצים של Windows עצמו. תקלות שנמצאו ותוקנו:
- Remote Control דחה threads מפרויקט כי `DISABLE_TELEMETRY` היה מוגדר. הוסר.
- threads מפרויקט רצים ב-auto mode ולא מבקשים אישור. נוספו חסימות `ask` לפקודות מחיקה וכלל אישור אחד ב-`CLAUDE.md`.
- ה-plugins וה-skills האישיים שלי מהחשבון הופיעו בסשן אצל הלקוח, עם תיאורים על החיים הפרטיים שלי. כובו עם `skillOverrides`.
- כלל `Write(...)` ב-`deny` לא חל על כלי קבצים (רק `Edit(...)`). הוסר.
- כש-Remote Control במכונה לא היה מחובר, thread מהפרויקט רץ על המחשב שלי. ראו את האזהרה על תיבת האישור למעלה.

**סבב שביעי, 13.12.2026, התקנה בשורה אחת מה-repo הציבורי:** השורה מ-Win+R הורידה את הערכה, setup רץ עד הסוף, Remote Control עלה, והסשן "Install Test - 13.12.2026" ענה מ-claude.ai/code עם שם המחשב. cleanup מחק הכול, כולל הערכה שהורדה. תקלות שנמצאו:
- כששם המשתמש ב-Windows בעברית, `%TEMP%` הוא נתיב קצר (`C:\Users\860D~1\...`), ופקודות הקבצים של PowerShell נכשלות עליו. ההתקנה נכשלה בשקט. תוקן: ההורדה נשמרת ב-`C:\ClaudeSupport`.
- כשפריסת המקלדת בעברית, השורה מוקלדת בחלון "הפעלה" באותיות עבריות. להחליף לאנגלית (Alt+Shift) לפני שמדביקים או מקלידים.
- דף ההתחברות של claude.ai ענה "Couldn't verify your browser" כשההקלדה הגיעה מ-VirtualBox. בהקלדה רגילה זה לא קרה.
- חלונות ההודעה נפתחו בלי פוקוס כשחלון אחר היה פעיל. תוקן.

### Mac
**לא נבדק בפועל, ולא עודכן למצב Remote Control.** אין סביבת Mac לבדיקה. נבדק רק תחביר (`bash -n`). התיקונים מהבדיקה ב-Windows הועברו גם לסקריפטים של Mac: חסימת החיבורים, הנחיות הסשן, ניקוי של `~/Library/Caches/claude-cli-nodejs` ושל `~/.npm`. ההודעות במק נשארו בעברית, כי לא ידוע איך Terminal מציג אותן.
