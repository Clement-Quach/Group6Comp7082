# Fortify

Fortify is a desktop security toolkit built with **Godot 4.7** (GDScript) for COMP 7082, Group 6. It puts several everyday security tools behind one dashboard: virus scanning with quarantine, file integrity monitoring, file encryption, file backup, network inspection, and system performance metrics. An optional AI assistant can summarise scan results.

- Platforms: Windows 10/11 (primary), Linux (exported and tested in CI)
- Engine: Godot 4.7.x, Forward Plus renderer
- Unit tests: [GUT](https://github.com/bitwes/Gut) (Godot) and pytest (Python scheduler)

---

## Table of contents
1. [Highlights](#highlights)
2. [Features](#features)
3. [Setup](#setup)
4. [Usage](#usage)
5. [Running the tests](#running-the-tests)
6. [Project layout](#project-layout)
7. [Known issues](#known-issues)
8. [Resolved issues](#resolved-issues)
9. [Scope changes](#scope-changes)

---

## Highlights

- **Virus checker:** scan files and folders to detect viruses, with quarantine for flagged files.
- **File utilities:** backup, encryption/locking, and file integrity checks in one place.
- **Network analysis tools:** local device and listening-port scans.
- **AI assistant:** ask questions and generate plain-language reports from scan results.
- **Performance metrics:** live CPU/RAM usage, top processes and anomaly detection.
- **Clean UI:** a simple, approachable interface designed to be easier to use than ClamAV.
- **Lightweight:** all of the above in a single small desktop app.

---

## Features

| Screen | What it does |
|---|---|
| **Dashboard** | Landing page with a live CPU/RAM usage widget, a quick file check, an "Ask AI" box and a report generator. |
| **Virus Check** | Scans a single file or a whole folder (recursively). Detection uses SHA-256 signature matching against an official database plus a user database, and heuristics (entropy check and a suspicious-string detector). Heuristic hits are marked "review recommended", not "infected". Flagged files can be moved to **quarantine**, where they can be restored, whitelisted or deleted. The signature database can be updated online. |
| **File Integrity** | Records file hashes and later reports each file as VALID, TAMPERED or MISSING. Checks can be run on demand or on a schedule. |
| **Encryption** | Encrypts and decrypts files with a password. An *Overwrite* toggle chooses between replacing the file and writing a separate copy. |
| **File Backup** | Creates a compressed (zstd) backup next to the original file (`<file>.bak_<timestamp>`), restores a file from its latest backup, and unpacks a backup into a normal file. |
| **Network Tools** | Lists local neighbours (ARP/neighbour table) and listening ports, using the operating system's own commands. |
| **Metrics** | Live CPU/RAM usage, a top-process table, and a basic anomaly detector. |
| **AI summaries** | Optional. Sends scan logs or network results to the Groq API for a plain-language report. |

---

## Setup

### Option A: Run a prebuilt demo (no Godot needed)
Every merge to `main` publishes a release with Windows and Linux builds.

1. Open the repository's **Releases** page on GitHub: <https://github.com/Clement-Quach/Group6Comp7082/releases>
2. Download `fortify-windows-<version>.zip` or `fortify-linux-<version>.zip`.
3. Unzip it and run `fortify-demo.exe` (Windows) or `fortify-demo.x86_64` (Linux; run `chmod +x` first).

AI features have a built in API key provided by us with rate limits.

The release builds are made by CI with the team's AI key embedded, so the AI features work in them. See [Known issues](#known-issues).

### Option B: Run from source

**Requirements**
- [Godot **4.7.x**](https://godotengine.org/download) (the standard build, not .NET). CI uses 4.7.2. The `config/features` entry in `fortify/project.godot` is `4.7`, so older versions will not open the project.
- Git
- Optional: Python 3.9+ for the integrity-check scheduler.

**Steps**
```bash
git clone https://github.com/Clement-Quach/Group6Comp7082.git
cd Group6Comp7082
```
1. Open Godot, click **Import**, and select `fortify/project.godot`.
2. Let the editor finish importing (the first import creates the hidden `.godot/` folder).
3. Press **F5** (Run Project). The main scene opens on the Dashboard.

Note that the Godot project is in the `fortify/` subfolder, not the repository root.

### Optional: enable the AI features
AI features need a [Groq](https://console.groq.com/) API key. Without one, the rest of the app works and AI buttons show an "AI response unavailable" message.

Provide the key in **one** of these ways:
- Set the environment variable `GROQ_API_KEY`, or
- Create `fortify/secrets.cfg` (it is git-ignored, so never commit it):
  ```ini
  [groq]
  api_key="your-key-here"
  ```

Without the key, nothing is sent anywhere. With it, scan results are sent to Groq's servers.

---

## Usage

Hover over the left sidebar to expand it. Each item opens one tool. Output from most tools appears in the terminal panel at the bottom of the window.

**Virus Check**
1. Choose **Check File** or **Check Folder** and pick a target.
2. Read the result in the terminal. "Known threat signature match" means the file's hash is in a signature database. "Review recommended" is a heuristic warning only, and high entropy can be normal (for example compressed or encrypted files).
3. **Open quarantine** shows quarantined files, where you can unlock (restore), whitelist or delete them.
4. **Update Definitions** downloads the latest official signature database (needs internet).
5. **Open Hash List** lets you add your own signatures or whitelist entries.
6. **AI Analysis** summarises today's scan log (needs a Groq key).

**Encryption**
1. Enter a password, then press **Encrypt** or **Decrypt** and select a file.
2. Leave **Overwrite** on to replace the file in place, or turn it off to be asked where to save a copy.
3. Keep your password safe. There is no recovery.

**File Backup**
- **Backup File** creates `<name>.bak_<timestamp>` beside the original.
- **Restore File** overwrites the original with its most recent backup.
- **Unpack Backup** turns a `.bak_` file into a normal file.

**File Integrity**
- Add files to the watch list, then run a check to see VALID / TAMPERED / MISSING per file.
- Use the **Schedule** dialog to run checks automatically (see below).

**Network Tools**
- **Local Devices** reads the OS neighbour table; **Listening Ports** lists ports open on this machine.

**Scheduled integrity checks (optional, Windows)**
A small Python monitor reads the schedule saved from the Schedule dialog and launches Godot headless at the chosen time. Setup, auto-start with Task Scheduler and troubleshooting are in
[`fortify/tools/fileIntegrityCheck/scheduler/README.md`](fortify/tools/fileIntegrityCheck/scheduler/README.md). Quick start from that folder:
```powershell
python integrity_scheduler.py --run-now      # run one check now
.\install_task.ps1 -StartNow                 # start at every logon
```

**Where data is stored**
Fortify keeps its databases, quarantine, logs and schedule in Godot's `user://` folder. On Windows this is `%APPDATA%\Godot\app_userdata\fortify\`.

---

## Running the tests

From the repository root:
```bash
# Godot unit tests (GUT)
godot --headless --path fortify -s addons/gut/gut_cmdln.gd -gdir=res://unit/main_tests -gexit

# Scheduler tests (pytest)
cd fortify/tools/fileIntegrityCheck/scheduler
python -m pip install pytest
python -m pytest -q
```
Run the project in the editor at least once first, so the `.godot/` import cache exists. GitHub Actions runs both suites on every push and pull request (`.github/workflows/tests.yml`).

---

## Project layout

```
.github/workflows/      CI: unit tests, and demo build + release on merge to main
fortify/
  project.godot         Godot project (open this)
  gui/                  Screens, shared UI parts, styles, navigation
  tools/                Logic for each feature (virusCheck, virusDB, virusQuarantine,
                        fileIntegrityCheck, EncryptionTools, fileBackup, networkScan,
                        performanceMetrics, aiSummary, LogController)
  unit/main_tests/      GUT unit tests
  addons/gut/           GUT test framework (third party)
```

---

## Known issues (DRAFT)

These are the problems and limits that remain in the current build. Items fixed earlier are listed under [Resolved issues](#resolved-issues).

### Open defects

| # | Issue | Impact | Workaround |
|---|---|---|---|
| 1 | The AI key is written into release builds by the CI workflow (`GROQ_SECRET`). | The key is packed into the exported build (`include_filter="secrets.cfg"`), so users will be unable to use their own key. It may be rate-limited or revoked. | When running from source, use your own key via `GROQ_API_KEY` or `secrets.cfg`. |
| 2 | The file integrity scheduler is compiled only for windows. | Linux users will be unable to schedule integrity checks| File integrity can be done in batch on a regular basis|

### Limitations

**Security tools**
- **Detection is signature and heuristic based.** A modified or unknown sample will not match a hash, and the entropy and suspicious-string checks can give false positives.
- **Encryption uses Godot's built-in `FileAccess.open_encrypted_with_pass`.** Encrypted files can be opened by Fortify (or another Godot app), but not by standard tools such as OpenSSL or 7-Zip. The scheme has not been independently reviewed. A forgotten password cannot be recovered, and encrypting with **Overwrite** on replaces the original file.
- **Backups are stored next to the original file** (`.bak_<timestamp>`). They guard against accidental edits, not disk failure or ransomware that affects the whole folder. There is no off-machine or cloud backup.

**Network and system**
- **Windows is the primary platform.** Linux builds are produced and the metrics sampler supports Linux, but the scheduler's auto-start is Windows-only (see below). macOS is not tested.
- **Network Tools read the output of OS commands.** The neighbour table can leave out devices, so "Local Devices" is not a complete list of everyone on the network. Output differs between Windows and Linux.
- **Metrics support Windows and Linux only.** On any other system, including macOS, the sampler returns an "Unsupported OS" error.
- **Scheduled integrity checks are Windows-oriented.** The scheduler is a separate Python process and its auto-start uses Windows Task Scheduler (`install_task.ps1`). On Linux, start `integrity_scheduler.py` yourself. It needs Python on the PATH and a Godot project that has been opened once. If the computer was off at the scheduled time, it runs one catch-up check and does not replay every missed run.

**Online features**
- **Signature updates need internet.** They download from the project's GitHub release (`db-latest`). Offline, Fortify uses the last database it downloaded, or none if it has never updated.
- **AI features need a Groq API key and internet.** Scan logs and network results are sent to a third-party service, so do not use them with sensitive data. AI output can be wrong and is advisory only.

---

## Scope changes

The planned scope was the feature set listed under [Highlights](#highlights). This section states how the delivered project differs from that plan.

### Delivered as planned
| Planned | Delivered |
|---|---|
| Virus checker | Scan a file or folder (recursive) against official and user signature databases, plus entropy and suspicious-string heuristics. |
| File utilities | Backup (compressed, with restore and unpack), password encryption/decryption, and file integrity checks. |
| Network analysis tools | Local device (neighbour table) and listening-port scans. |
| AI assistant | Free-form chat, plus generated reports for network scans and virus-scan logs. |
| Performance metrics | Live CPU/RAM usage, a top-process table and anomaly detection. |
| Clean UI | One window with a collapsible sidebar, shared theme, tooltips and a terminal-style output panel. |

### Changed from the plan
- **Integrity checks run on a schedule.** The scheduler, a Python process that launches Godot headless, was added so checks do not depend on the app being open. This was not part of the original feature list.
- **The virus signature database is updatable.** Official signatures are downloaded from a GitHub release, and users can add their own signatures or whitelist entries.
- **Automated testing and releases were added.** Unit tests (GUT and pytest) run in CI, and merging to `main` builds and publishes Windows and Linux demos.

### Not delivered or reduced
- **No real-time (on-access) protection.** Scanning is started by the user. Only integrity checks can run on a schedule.
- **"Better than ClamAV" and "lightweight" are design goals, not measured results.** We have not benchmarked memory use, scan speed or detection rate against ClamAV, and Fortify's detection is far smaller in scope.

---

## Team and credits

COMP 7082 Group 6. See the repository's contributor list for who built what.

Third-party: [GUT](https://github.com/bitwes/Gut) (MIT licence, in `fortify/addons/gut/`), the [Godot Engine](https://godotengine.org/) (MIT), and the [Groq](https://groq.com/) API for optional AI summaries.
