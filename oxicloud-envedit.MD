# oxicloud-envedit — Anleitung

Web-Editor für die OxiCloud-Konfiguration `/etc/oxicloud/.env` einer mit
`install-oxicloud.sh` installierten OxiCloud. Im Browser lassen sich
Variablen ein- und ausschalten und Werte ändern. Die Beschreibungen
lassen sich zwischen Deutsch und Englisch umschalten oder übersetzen. Jede
Änderung wird vor dem Speichern als Diff angezeigt. Nach dem Speichern kann
OxiCloud neu starten; schlägt das fehl, wird die vorherige `.env`
automatisch wiederhergestellt.

Version: 1.2
Lizenz: MIT
Voraussetzungen: Debian/Ubuntu mit systemd, Python 3.9+ (nur
Standardbibliothek, keine pip-Pakete, kein CDN), Paket `acl`,
`install-oxicloud.sh` ab 1.30 empfohlen (1.31 für das englische Original).

Gedacht für den Einsatz **im lokalen Netz** — mit Benutzer und Passwort,
aber ausdrücklich nicht für den Zugriff aus dem Internet.

---

## Versionshistorie

| Version | Änderung |
|---|---|
| 1.0 | Erste Fassung: Weboberfläche mit Login, Schalter/Werte, Diff-Vorschau, Speichern über root-Hilfsdienst mit Backup, Neustart, Health-Check und Rollback; Backups wiederherstellen; Übersetzen im Link-Modus sowie per DeepL/LibreTranslate; `example.env.de` pflegen |
| 1.0.1 | Installer setzt das Leserecht auf die englische Vorlage `/opt/oxicloud/example.env` |
| 1.1 | Sammelaktionen „Aus deutscher Vorlage übernehmen“ und „Restliche online übersetzen“; Claude als Übersetzer; Abschnittsköpfe übersetzbar; Anzeigefehler „null“ behoben |
| **1.2** | **Fix „Invalid cross-device link“ beim Speichern** unter systemd; neues Layout **Liste + Detailbereich** mit Übersicht; **Sprachumschaltung** Deutsch/Englisch inkl. `ENV_LANGUAGE` in `install.conf` |

---

## Neuerungen in 1.2

**1. Fix: „Invalid cross-device link“ beim Speichern.** systemd hängt die
in `ReadWritePaths` genannten Verzeichnisse `state/` und `queue/` als getrennte
Bereiche ein; ein Verschieben zwischen ihnen scheitert mit `EXDEV`. Behoben an
zwei Stellen: Die Unit gibt jetzt den gemeinsamen Bereich
`/var/lib/oxicloud-envedit` frei (geschrieben werden darf trotzdem nur in
`state/` und `queue/`, weil das Verzeichnis selbst und `results/` root
gehören), und die Weboberfläche legt ihre Temp-Datei direkt in `queue/` ab.
Der Hilfsdienst überspringt solche Dateien (Name mit Punkt am Anfang) und
räumt nur Reste älter als zwei Minuten auf.

**2. Layout Liste + Detailbereich.** Links eine kompakte Liste aller Variablen,
nach Abschnitten gruppiert; rechts Schalter, Wert und Beschreibung der
gewählten Variable. Ohne Auswahl zeigt rechts eine Übersicht Statistik,
Sammelaktionen und die Spracheinstellung. Bedienung per Maus oder ↑/↓.

**3. Sprachumschaltung.** Alle Beschreibungen der `.env` lassen sich auf
`example.env.de` oder die originale `example.env` umstellen; beim Speichern
kann `ENV_LANGUAGE` in `install.conf` mitgezogen werden (siehe „Sprache“).

---

## Installation

```bash
tar xzf oxicloud-envedit-1.2.tar.gz
cd oxicloud-envedit
sudo bash install-envedit.sh
```

Am Ende zeigt das Script:

- die Adresse, z. B. `https://192.168.1.53:8095`
- den SHA-256-Fingerabdruck des selbstsignierten Zertifikats — beim ersten
  Aufruf die Browser-Warnung damit vergleichen
- das Startpasswort für den Benutzer `admin` (**wird nur einmal angezeigt**)

| Option | Wirkung |
|---|---|
| `--port 8095` | anderer Port (1024–65535) |
| `--listen ::` | IPv4 und IPv6 (ohne IPv6 fällt der Dienst auf `0.0.0.0` zurück) |
| `--no-tls` | nur HTTP — ausschließlich hinter einem HTTPS-Reverse-Proxy sinnvoll |
| `--no-hardening` | systemd-Härtung aus (wird bei Startproblemen auch automatisch versucht) |
| `--uninstall [--purge]` | entfernen; `--purge` löscht auch Konfiguration, Benutzer, Zertifikat und Protokoll |

Was installiert wird:

| Was | Wo |
|---|---|
| Programm | `/usr/local/lib/oxicloud-envedit/` (Python + `static/`) |
| Befehl | `/usr/local/sbin/oxicloud-envedit` |
| Konfiguration, TLS-Zertifikat | `/etc/oxicloud-envedit/` (`750`, `root:oxicloud-envedit`) |
| Benutzerkonten, Audit-Log, Übersetzungs-Cache | `/var/lib/oxicloud-envedit/state/` (`700`, Dienstbenutzer) |
| Auftragswarteschlange | `/var/lib/oxicloud-envedit/queue/` (`700`, Dienstbenutzer) |
| Ergebnisse des Hilfsdienstes | `/var/lib/oxicloud-envedit/results/` (`750`, `root:oxicloud-envedit`) |
| systemd | `oxicloud-envedit.service`, `oxicloud-envedit-apply.path`, `oxicloud-envedit-apply.service` |
| Systembenutzer | `oxicloud-envedit` (kein Login, kein Home) |

### Update

```bash
rm -rf oxicloud-envedit
tar xzf oxicloud-envedit-<version>.tar.gz && cd oxicloud-envedit
sudo bash install-envedit.sh
```

Konfiguration, Benutzerkonten und Zertifikat bleiben erhalten; es wird kein
neuer `admin` angelegt. Offene Browser-Sitzungen müssen sich danach neu
anmelden — ungespeicherte Änderungen vorher speichern.

### Entfernen

```bash
sudo bash install-envedit.sh --uninstall            # Programm, Units, ACLs entfernen
sudo bash install-envedit.sh --uninstall --purge    # zusätzlich Konfiguration und Daten
```

Die `.env` und ihre Backups bleiben in jedem Fall unverändert.

---

## Benutzer und Rollen

Bei der Installation entsteht `admin` mit Zufallspasswort. Die Konten gelten
nur für den Editor; es sind keine Linux-Benutzer.

```bash
sudo oxicloud-envedit user add anna                    # Administrator, Passwort wird abgefragt
sudo oxicloud-envedit user add gast --role viewer --random
sudo oxicloud-envedit user passwd anna                 # oder --random
sudo oxicloud-envedit user del gast
sudo oxicloud-envedit user list
```

| Rolle | Darf |
|---|---|
| `admin` | alles: ändern, speichern, übersetzen, Backups wiederherstellen, geheime Werte anzeigen, Installer-Sprache setzen |
| `viewer` | nur lesen — keine geheimen Werte, kein Speichern, kein Übersetzen |

Passwörter müssen mindestens 10 Zeichen lang sein. Das eigene Passwort lässt
sich im Browser unter Benutzername → „Passwort ändern“ ändern; andere
Sitzungen desselben Benutzers werden dabei abgemeldet.

**Empfehlung:** Startpasswort sofort ändern oder einen eigenen Admin anlegen
und `admin` löschen.

---

## Sicherheitskonzept

```
 Browser ──HTTPS──▶ oxicloud-envedit.service      (Benutzer oxicloud-envedit, gehärtet)
                      │  liest /etc/oxicloud/.env (nur per ACL, nur diese Datei)
                      │  legt Auftrag ab ──▶ /var/lib/oxicloud-envedit/queue/
                      ▼
          oxicloud-envedit-apply.path ──▶ oxicloud-envedit-apply.service (root, nur bei Bedarf)
                      prüft Auftrag · Sperre wie install-oxicloud.sh · Backup
                      · schreibt .env atomar · Neustart · Prüfung · ggf. Rollback
```

- **Rechtetrennung:** Die Weboberfläche läuft nie als root und kann die `.env`
  nur lesen. Geschrieben wird ausschließlich vom kurzlebigen root-Hilfsdienst.
  Er prüft jeden Auftrag erneut. Erlaubt sind nur Kommentare, Leerzeilen und
  `KEY=WERT`. Steuerzeichen oder Zeilenumbrüche im Wert lehnt er ab, ebenso
  einen Wert, der mit `\` endet (systemd würde sonst die nächste Zeile
  anhängen). Angenommen werden nur Auftragsdateien des Dienstbenutzers, ohne
  Symlinks.
- **Minimale Leserechte:** Per POSIX-ACL darf `oxicloud-envedit` genau diese
  Dateien lesen:
  - `/etc/oxicloud/.env`
  - `/etc/oxicloud/example.env.de`
  - `/opt/oxicloud/example.env`

  `install.conf`, `.db_password`, die Backups und die Nutzerdaten bleiben für
  ihn gesperrt. Es gibt keine Gruppenmitgliedschaft in `oxicloud`, die den
  Storage öffnen würde. `install-oxicloud.sh` (ab 1.30/1.31) erneuert diese
  ACLs bei jedem Lauf.
- **Nur im LAN:** Anfragen von außerhalb von `allowed_networks` werden mit 403
  beantwortet, noch vor der Anmeldung.
- **Anmeldung:**
  - Passwörter werden mit scrypt gehasht.
  - Nach 5 Fehlversuchen ist die Anmeldung 15 Minuten gesperrt, je IP und Benutzer.
  - Das Sitzungscookie ist HttpOnly, Secure und SameSite=Strict.
  - Eine Sitzung endet nach 30 Minuten Inaktivität, spätestens nach 8 Stunden.
  - Jede ändernde Anfrage braucht ein CSRF-Token und dieselbe Herkunft.
- **TLS:** selbstsigniertes ECDSA-P-256-Zertifikat, mindestens TLS 1.2.
- **Geheime Werte** (Passwörter, Tokens, Verbindungs-URLs mit Passwort) werden
  nicht an den Browser geschickt. „Anzeigen“ lädt einen Wert einzeln nach, und
  das wird protokolliert. In der Diff-Vorschau sind solche Werte maskiert.
- **Protokoll:** Anmeldungen, Speichern, Wiederherstellen, Übersetzen und das
  Anzeigen geheimer Werte landen im Journal und in
  `/var/lib/oxicloud-envedit/state/audit.log`.
- **Keine Kollision mit dem Installer:** Der Hilfsdienst nutzt dieselbe
  Sperrdatei wie `install-oxicloud.sh` (`/var/run/oxicloud-install.lock`).
  Wurde die `.env` seit dem Laden geändert, verweigert er das Speichern
  (Konflikterkennung per SHA-256).
- **Browser:** strenge Content-Security-Policy, keine externen Skripte,
  `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`.

---

## Bedienung

### Aufbau

Links stehen alle Variablen als Liste, nach Abschnitten gruppiert:

| Zeichen | Bedeutung |
|---|---|
| ● grün | aktiv (`KEY=wert`) |
| ○ | auskommentiert (`#KEY=wert`) |
| ● rot | aktiv, aber von einer späteren Zeile mit demselben Namen überschrieben |
| ● lila (rechts) | ungespeicherte Änderung |
| `EN` | Beschreibung ist noch englisch |
| 🔒 | Wert wird von `install-oxicloud.sh` verwaltet |
| `Bsp` | Beispielzeile aus einem Erklärungstext |
| ℹ | reiner Hinweistext ohne Variable |

Rechts erscheint zur gewählten Variable ihr ganzer Block mit Schalter, Wert
und Beschreibung — auch mit allen anderen Variablen, die zu derselben
Beschreibung gehören. Ein Klick auf eine Abschnittsüberschrift zeigt die
Einleitung des Abschnitts. **„Übersicht“** oben zeigt Statistik,
Sammelaktionen und die Spracheinstellung. Mit ↑/↓, Pos1 und Ende blätterst
du in der Liste (Fokus in der Liste).

### Variablen bearbeiten

- **Schalter:** aktiv (`KEY=wert`) ↔ inaktiv (`#KEY=wert`). Der Wert bleibt
  beim Ausschalten erhalten.
- **Werte:** `true`/`false` als Umschalter, alles andere als Textfeld.
- **Inline-Kommentare** in auskommentierten Zeilen (`#X=oidc   # nur OIDC`)
  werden beim Aktivieren entfernt — systemd würde sie sonst als Teil des Werts
  lesen. Solange die Zeile inaktiv ist, bleiben sie stehen.
- **Geheime Werte** sind maskiert. „anzeigen“ lädt den Klartext (wird
  protokolliert). Ein leeres Feld löscht ein nicht angezeigtes Geheimnis
  **nicht**; zum Leeren erst anzeigen, dann löschen.
- **„Installer 🔒“:** Diese Werte setzt `install-oxicloud.sh` bei jedem Lauf
  neu (Datenbank, Storage-Pfad, Port …). Sie sind gesperrt und lassen sich per
  Klick entsperren; eine Änderung hält dann aber nur bis zum nächsten
  Installer-Lauf. Dauerhaft ändert man sie in `/etc/oxicloud/install.conf`.
  „Installer\*“ heißt: Der Wert wird nur überschrieben, wenn die passende
  Einstellung (`ENV_OVERRIDE_…`, `REVERSE_PROXY_IPS`, `ENABLE_PLUGINS`) in
  `install.conf` gesetzt ist.
- **↺** verwirft die Änderung einer Zeile, „Verwerfen“ oben alle.

### Filter und Suche

Filter: Alle, Aktiv, Geändert, Nicht übersetzt, Installer, Geheim. Die Suche
findet Variablennamen, Werte und Beschreibungstexte.

### Speichern

„Prüfen & speichern“ (oder Strg+S) zeigt zuerst eine Diff-Vorschau. Danach
wahlweise:

- OxiCloud neu starten und die Erreichbarkeit prüfen
- bei Fehlschlag automatisch die vorherige `.env` wiederherstellen und
  OxiCloud damit erneut starten
- geänderte Beschreibungen auch in `example.env.de` übernehmen
- bei einer Sprachumstellung `ENV_LANGUAGE` in `install.conf` mitziehen

Vor jedem Schreiben entsteht ein Backup. Werden nur Beschreibungen oder
inaktive Zeilen geändert, startet der Editor OxiCloud nicht neu. Das Ergebnis
zeigt die durchgeführten Schritte, bei einem Fehlschlag auch die letzten
Journal-Zeilen von OxiCloud (Passwörter darin maskiert).

### Backups

„Backups“ listet alle `.env`-Backups unter `/etc/oxicloud/backups/` — vom
Editor und von `install-oxicloud.sh`, mit derselben Aufbewahrung (10 Stück).
Wiederherstellen mit einem Klick; vorher wird der aktuelle Stand gesichert,
auf Wunsch startet OxiCloud danach neu.

---

## Sprache: Deutsch oder Englisch

In der Übersicht unter **„Sprache der Beschreibungen“** stellt ein Umschalter
alle Beschreibungen der `.env` auf `example.env.de` (Deutsch) oder auf die
originale `example.env` (Englisch) um. Werte und Schalter bleiben dabei
unverändert. Die Anzeige richtet sich nach dem tatsächlichen Inhalt der
`.env`; weicht die Markierungszeile davon ab, steht das als Hinweis daneben.

Beim Speichern setzt der Editor die Markierungszeile
`# install-oxicloud.sh: env-language=…` und, wenn die Option gesetzt ist,
auch `ENV_LANGUAGE` in `/etc/oxicloud/install.conf` (vorher Backup, Datei
bleibt root-only `600`). So verwenden Editor und `install-oxicloud.sh` immer
dieselbe Sprache, und der Installer baut die `.env` beim nächsten Lauf nicht
wieder um.

Mit **„Nur die Installer-Sprache setzen“** lässt sich `ENV_LANGUAGE` auch
allein auf `de`, `en` oder leer (Installer verwaltet die Sprache nicht)
setzen — dann baut `install-oxicloud.sh` die `.env` beim nächsten Lauf
gegebenenfalls selbst um.

---

## Übersetzen

### Einmalig: vollständige deutsche Vorlage

Dem Projekt liegt eine vollständig übersetzte `example.env.de` bei. Nach
`/etc/oxicloud/` kopieren (eine vorhandene eigene Fassung vorher sichern):

```bash
sudo cp /etc/oxicloud/example.env.de /etc/oxicloud/example.env.de.alt   # falls vorhanden
sudo cp example.env.de /etc/oxicloud/example.env.de
sudo chmod 644 /etc/oxicloud/example.env.de
```

In der Übersicht übernimmt dann **„Aus deutscher Vorlage übernehmen“** alle
deutschen Texte auf einmal (oder „Deutsch“ im Sprach-Umschalter). Mit dem
Filter „Geändert“ lassen sie sich durchsehen, gespeichert wird wie gewohnt.

### Nach OxiCloud-Updates: nur die neuen Texte

Neue Variablen hängt `install-oxicloud.sh` mit englischem Text und der
Markierung „[noch nicht übersetzt]“ an. Der Editor zeigt sie mit `EN` an.

- **„Restliche online übersetzen“** übersetzt alle offenen Blöcke in einem
  Durchgang (DeepL, Claude oder LibreTranslate nötig).
- Einzeln: Block wählen → „Übersetzen“ → online übersetzen oder im
  Link-Modus „In DeepL öffnen“, Übersetzung zurückkopieren, „Als Kommentar
  formatieren“, „Übernehmen“.
- Beim Speichern landen die Übersetzungen auf Wunsch auch in
  `example.env.de` — so ist jede Übersetzung nur einmal nötig, und der
  Hinweis des Installers verschwindet.

Beim Übersetzen bleiben Variablennamen, Code in Backticks, Pfade, URLs,
`{PLATZHALTER}` und `--optionen` unverändert. Listen, Tabellen und
Codezeilen behalten ihr Format.

### Übersetzer einrichten

| `translator.backend` | Ablauf | Daten verlassen den Server? |
|---|---|---|
| `link` (Standard) | je Block „In DeepL öffnen“ / „In Google öffnen“ | nein (nur der Browser) |
| `claude` | Sammel- und Einzelübersetzung; beste Qualität bei Fachtexten, kostet wenige Cent je Update | ja, an Anthropic |
| `deepl` | Sammel- und Einzelübersetzung, kostenloser Developer-Tarif | ja, an DeepL |
| `libretranslate` | Sammel- und Einzelübersetzung, z. B. eigene Instanz im LAN | an die angegebene Instanz |

**Claude** (API-Schlüssel unter console.anthropic.com):

```json
"translator": { "backend": "claude", "claude_api_key": "sk-ant-…", "claude_model": "claude-sonnet-5-5" }
```

**DeepL:** Der kostenlose Developer-Tarif enthält laut DeepL insgesamt
1 000 000 Zeichen; das Kontingent wird nicht monatlich zurückgesetzt. Die
ganze `example.env` hat etwa 96 000 Zeichen, Updates nur wenige hundert. Für
die Anmeldung verlangt DeepL eine Kredit- oder Debitkarte. Schlüssel, die auf
`:fx` enden, gehen automatisch an die Free-API.

```json
"translator": { "backend": "deepl", "deepl_api_key": "xxxxxxxx-xxxx-…:fx" }
```

**LibreTranslate:**

```json
"translator": { "backend": "libretranslate", "libretranslate_url": "http://192.168.1.60:5000" }
```

Nach jeder Änderung: `sudo systemctl restart oxicloud-envedit`. Übersetzungen
werden zwischengespeichert; derselbe Text kostet kein zweites Mal.

---

## Konfiguration `/etc/oxicloud-envedit/config.json`

Nur Abweichungen vom Standard eintragen. Danach
`sudo systemctl restart oxicloud-envedit`. Prüfen mit
`sudo oxicloud-envedit check-config`.

| Schlüssel | Standard | Bedeutung |
|---|---|---|
| `listen_host` / `listen_port` | `0.0.0.0` / `8095` | Adresse und Port |
| `tls`, `tls_cert`, `tls_key` | `true`, `/etc/oxicloud-envedit/tls.crt`/`.key` | HTTPS |
| `allowed_networks` | `127.0.0.0/8`, `::1/128`, `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `fc00::/7`, `fe80::/10` | nur diese Clients werden bedient |
| `trusted_proxies` | `[]` | Reverse-Proxy-IPs, deren `X-Forwarded-For` gilt |
| `session_idle_minutes` / `session_max_hours` | `30` / `8` | Sitzungsdauer |
| `translator.backend` | `link` | `link`, `deepl`, `claude`, `libretranslate` |
| `translator.claude_api_key` / `claude_model` | leer / `claude-sonnet-5-5` | Claude |
| `translator.deepl_api_key` / `deepl_formality` | leer / `prefer_less` | DeepL |
| `translator.libretranslate_url` / `libretranslate_api_key` | leer | LibreTranslate |
| `env_file` | `/etc/oxicloud/.env` | bearbeitete Datei |
| `template_dirs` | `["/opt/oxicloud"]` | Suche nach `example.env` |
| `de_template` | `/etc/oxicloud/example.env.de` | deutsche Vorlage |
| `install_conf` | `/etc/oxicloud/install.conf` | für `ENV_LANGUAGE` |
| `backup_dir` / `backup_keep` | `/etc/oxicloud/backups` / `10` | Backups (gemeinsam mit dem Installer) |
| `service_name` | `oxicloud` | neu zu startender Dienst |
| `health_timeout_seconds` / `health_expected_codes` | `40` / `[200, 301, 302, 401]` | Prüfung nach dem Neustart |
| `managed_keys` | `OXICLOUD_DB_CONNECTION_STRING`, `DATABASE_URL`, `OXICLOUD_STORAGE_PATH`, `OXICLOUD_STATIC_PATH`, `OXICLOUD_SERVER_PORT` | vom Installer verwaltet (gesperrt) |

### Hinter Nginx Proxy Manager

Proxy-Host auf `https://<server-ip>:8095` (Scheme `https`) zeigen lassen und
die IP des NPM in `trusted_proxies` eintragen. Das NPM-Netz muss in
`allowed_networks` liegen. Für den Zugriff aus dem Internet ist das Werkzeug
ausdrücklich **nicht** gedacht.

---

## Zusammenspiel mit install-oxicloud.sh

- gemeinsame Sperrdatei `/var/run/oxicloud-install.lock`: Läuft der
  Installer, meldet der Editor beim Speichern „install-oxicloud.sh läuft
  gerade“ — danach einfach erneut speichern;
- gemeinsamer Backup-Ordner `/etc/oxicloud/backups/` mit derselben
  Aufbewahrung;
- Konflikterkennung: Hat der Installer die `.env` geändert, während der
  Editor offen war, verweigert der Editor das Speichern („Bitte neu laden“);
- der Installer (ab 1.30/1.31) erneuert die Leserechte des Editors und zeigt
  dessen Adresse in seiner Zusammenfassung;
- der Editor kann `ENV_LANGUAGE` in `install.conf` setzen, damit beide
  dieselbe Sprache verwenden.

---

## Fehlersuche

```bash
systemctl status oxicloud-envedit oxicloud-envedit-apply.path
journalctl -u oxicloud-envedit -u oxicloud-envedit-apply -n 50
sudo oxicloud-envedit check-config
```

**„Fehler: [Errno 18] Invalid cross-device link“ beim Speichern:**
Betrifft 1.1. Auf 1.2 aktualisieren. Sofortlösung für 1.1:
```bash
sudo sed -i 's#^ReadWritePaths=.*#ReadWritePaths=/var/lib/oxicloud-envedit#' /etc/systemd/system/oxicloud-envedit.service
sudo systemctl daemon-reload && sudo systemctl restart oxicloud-envedit
```

**„Der Hilfsdienst hat nicht geantwortet“:**
Fast immer läuft die Path-Unit nicht:
`sudo systemctl enable --now oxicloud-envedit-apply.path`. Details:
`journalctl -u oxicloud-envedit-apply -n 30`.

**„install-oxicloud.sh läuft gerade“:**
Der Installer hält die gemeinsame Sperre. Nach dessen Ende erneut speichern.

**„Die .env wurde inzwischen geändert … Bitte neu laden“:**
Die Datei hat sich seit dem Laden geändert (meist durch den Installer). Neu
laden und die Änderungen erneut vornehmen.

**„Zu viele Fehlversuche“:**
Nach 5 falschen Passwörtern ist die Anmeldung für 15 Minuten gesperrt.
Sofort freigeben: `sudo systemctl restart oxicloud-envedit` (Sperren liegen
nur im Speicher). Passwort vergessen:
`sudo oxicloud-envedit user passwd admin --random`.

**Browser warnt vor dem Zertifikat:**
Gewollt bei selbstsigniertem Zertifikat. Fingerabdruck vergleichen:
```bash
openssl x509 -in /etc/oxicloud-envedit/tls.crt -noout -fingerprint -sha256
```
Neues Zertifikat (z. B. nach IP-Wechsel): `tls.crt` und `tls.key` löschen und
`install-envedit.sh` erneut ausführen.

**Kein „Englisches Original“ / Englisch-Umschalter ausgegraut:**
Der Editor kann `/opt/oxicloud/example.env` nicht lesen. Beheben:
```bash
sudo setfacl -m u:oxicloud-envedit:x /opt/oxicloud
sudo setfacl -m u:oxicloud-envedit:r /opt/oxicloud/example.env
```
`install-oxicloud.sh` ab 1.31 erledigt das bei jedem Lauf.

**Dienst startet nicht (z. B. in einem unprivilegierten LXC-Container):**
Der Installer versucht es automatisch ohne Härtung. Sonst:
`sudo bash install-envedit.sh --no-hardening`.

**„setfacl: Operation not supported“ / Editor kann die `.env` nicht lesen:**
Das Dateisystem unterstützt keine ACLs. Unter ext4/xfs/btrfs ist das Standard;
bei exotischen Mounts `acl` als Mount-Option prüfen.

**Online-Übersetzung: „Zugriff verweigert“ / „Kontingent aufgebraucht“ / „ausgelastet“:**
API-Schlüssel in `config.json` prüfen, bei DeepL das Kontingent, bei
„ausgelastet“ eine Minute warten und erneut versuchen.

---

Lizenz: **MIT**
