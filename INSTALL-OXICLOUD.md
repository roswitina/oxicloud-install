# install-oxicloud.sh — Anleitung

Native (Nicht-Container-)Installation von OxiCloud, die den Quellcode
**direkt auf dem Zielserver** klont, kompiliert und als systemd-Dienst
betreibt — im Gegensatz zum separaten Prebuilt-Tooling
(`build-package.sh`/`install.sh`/`update.sh`), das auf einer separaten
Build-Maschine kompiliert und ein fertiges `.tar.gz` verteilt.

Version: 1.31
Lizenz: MIT

Zum Bearbeiten der `/etc/oxicloud/.env` im Browser gibt es den Web-Editor
**oxicloud-envedit** mit eigener Anleitung (`oxicloud-envedit.md`).

---

## Versionshistorie

| Version | Änderung |
|---|---|
| 1.9 | Ursprüngliche Fassung |
| 1.10 | `REPO_URL` konsistent auf `AtalayaLabs/OxiCloud`; systemd-Hardening ergänzt |
| 1.11 | `set -e`-Fallstrick bei Node.js-LTS-Ermittlung behoben; DB-Passwort wird bei jedem Lauf durchgesetzt; DB-Passwort nicht mehr im world-readable systemd-Unit-File |
| 1.12 | `sudo` fehlte in der Preflight-Paketliste (LXC-Minimal-Templates) |
| 1.13 | Automatisches Health-Check-Rollback, DB-Backup vor jeder Migration, Log-Rotation, `git fetch`+`reset --hard` statt `pull`, harter Diskspace-Abbruch, Firewall-Hinweis, Webhook-Benachrichtigung |
| 1.14 | Aufbewahrungsgrenze für generische Zeitstempel-Backups (`GENERIC_BACKUP_KEEP`) |
| 1.15 | Health-Check-Skip bei fester `ENV_OVERRIDE_SERVER_HOST`; Health-Check auch bei Erstinstallation; Rollback-Status in Webhook-Meldung; `chown -R` nur bei Bedarf |
| 1.16 | Optionale Selbstprüfung auf neuere Script-Version gegen GitHub (`CHECK_FOR_UPDATES`) |
| 1.17 | Selbstheilung bei fehlschlagendem `cargo build --release --locked` (Cargo.lock-Konflikt) |
| 1.18 | Review-Runde mit 13 Fixes/Verbesserungen (u. a. `current-good`-Rollback-Anker, konfigurierbare Health-Check-Codes, `DRY_RUN`), siehe „Neuerungen in 1.18“ |
| 1.19 | Update-Hinweis zusätzlich im Zusammenfassungsblock, siehe „Neuerung in 1.19“ |
| 1.20 | Schalter `AUTO_REPAIR_MODIFIED_MIGRATIONS` für geänderte, bereits angewendete Migrationen, siehe „Neuerung in 1.20“ |
| 1.21 | `.env`-Abgleich übernimmt auch auskommentierte, optionale Variablen samt Erklärung, siehe „Neuerung in 1.21“ |
| 1.22 | Neue Einstellung `ENV_LANGUAGE`: `.env` auf Deutsch oder Englisch, geprüfter Umbau, siehe „Neuerung in 1.22“ |
| 1.23 | Update-Hinweis nur bei **neuerer** Version auf GitHub, siehe „Fix in 1.23“ |
| 1.24 | Ruhigere Läufe: virtuelle Pakete erkannt, Ressourcen-Hinweis nur beim Bauen, siehe „Fix in 1.24“ |
| 1.25 | Bugfix stiller Abbruch nach dem Preflight-Check (SIGPIPE); unerwartete Abbrüche mit Zeilennummer, siehe „Fix in 1.25“ |
| 1.26 | Zusammenfassung zeigt den Stand der `.env` und weist auf veraltete Übersetzungen hin, siehe „Neuerung in 1.26“ |
| 1.27 | Security- und Robustheits-Review: DB-Passwort nicht mehr im Log und in Prozesslisten, Dienst darf nur noch in den Storage schreiben, zusätzliche systemd-Härtung, NodeSource ohne `curl \| bash` u. a., siehe „Neuerungen in 1.27“ |
| 1.28 | **Neuer Ablauf**: Bauen bei laufendem Dienst, Releases als Verzeichnisse (Binary + Frontend), Rollback nach Migration, **Konfigurationsdatei `/etc/oxicloud/install.conf`**, Backups unter `/var/backups/oxicloud`, Fortschrittsanzeige, `runuser` statt `sudo`, siehe „Neuerungen in 1.28“ |
| 1.29 | Reverse Proxy auf anderem Rechner: `REVERSE_PROXY_IPS` (echte Client-IPs + Port-Schutz per nftables), Erreichbarkeitsprüfung anhand der wirksamen `.env`, Health-Check-Fix, `OXICLOUD_PORT` wirkt jetzt auch in der `.env`, siehe „Neuerungen in 1.29“ |
| 1.30 | Review-Fixes: sichere Temp-Datei statt `/tmp/oxicloud-nft.err`, `.env`-Backup nur bei echter Änderung, `set_env_var()` aktiviert auskommentierte Zeilen an Ort und Stelle, Mount-Prüfung per `findmnt`, richtige URL in der Zusammenfassung; Zusammenspiel mit oxicloud-envedit, siehe „Neuerungen in 1.30“ |
| **1.31** | **oxicloud-envedit darf die englische Vorlage lesen** (ACL, wird bei jedem Lauf erneuert), siehe „Neuerung in 1.31“ |

---

## Grundidee

Ein einziges Script übernimmt Erstinstallation **und** spätere Updates:
einfach erneut ausführen. Es ist vollständig idempotent — ein zweiter Lauf
erkennt selbst, ob sich seit dem letzten Mal etwas geändert hat (neuer
Commit, geänderte Build-Features, ausstehende Migrationen), und baut bzw.
startet nur dann neu.

**Wichtig:** Dieses Script und das separate Prebuilt-Tooling
(`build-package.sh`/`install.sh`/`update.sh`) schließen sich gegenseitig
aus. Nicht beide gegen dasselbe `/opt/oxicloud` laufen lassen — entweder
der Server baut sich selbst (dieses Script), oder er bekommt ein fertiges
Paket von außen (Prebuilt-Tooling), nicht beides gemischt.

---

## Neuerung in 1.31

### Leserecht für den Web-Editor auf die englische Vorlage

Der Web-Editor **oxicloud-envedit** zeigt zu jeder Beschreibung auf Wunsch
das englische Original aus `/opt/oxicloud/example.env` und kann die `.env`
auf Englisch umstellen. `/opt/oxicloud` ist aber nur für den Dienstbenutzer
`oxicloud` zugänglich. Ist der Editor installiert, setzt das Script deshalb
bei jedem Lauf nach dem Abgleich zusätzlich:

```
setfacl -m u:oxicloud-envedit:x /opt/oxicloud
setfacl -m u:oxicloud-envedit:r /opt/oxicloud/example.env
```

Lesbar wird nur diese eine Datei, nicht der übrige Quellcode. Weil `git` die
Datei bei jedem Upstream-Update durch eine neue ersetzt (und die ACL damit
verloren geht), wird das Recht bei jedem Lauf erneuert. Ohne installierten
Editor passiert nichts.

---

## Neuerungen in 1.30

Review-Fixes und das Zusammenspiel mit dem Web-Editor oxicloud-envedit.

**1. Sicherheit: keine feste Temp-Datei mehr als root.** Die Fehlerausgabe von
`nft` ging bisher nach `/tmp/oxicloud-nft.err`. Ein lokaler Benutzer hätte
dort vorab einen Symlink anlegen können, und das Script hätte als root in die
verlinkte Datei geschrieben (durch `fs.protected_symlinks` nur abgemildert).
Jetzt wird eine zufällig benannte Datei per `mktemp` verwendet.

**2. Bugfix `.env`-Backups.** Vor dem Setzen der verwalteten Werte
(`DATABASE_URL`, Storage-Pfad, Port …) entstand bei **jedem** Lauf ein
Backup der `.env`, auch wenn sich nichts änderte. Nach `GENERIC_BACKUP_KEEP`
(10) ruhigen Läufen war das letzte Backup mit einem echten Unterschied
wegrotiert — derselbe Fehler, der in 1.28 bei den DB-Backups behoben wurde.
Die Werte werden jetzt in einer Arbeitskopie gesetzt; Backup und Schreiben
erfolgen nur, wenn sich dadurch wirklich etwas ändert. Bricht das Script
mittendrin ab, wird die Arbeitskopie (sie enthält das DB-Passwort) vom
EXIT-Trap gelöscht.

**3. `set_env_var()` aktiviert vorhandene Zeilen an Ort und Stelle.** Stand
eine Variable nur auskommentiert in der `.env` (`#KEY=…` oder `# KEY=…`),
hängte das Script bisher eine zweite, aktive Zeile ans Dateiende; die
auskommentierte Vorlage samt Erklärung stand weiter mitten in der Datei.
Jetzt wird die erste solche Zeile an ihrer Stelle aktiviert. Eingerückte
Beispiele im Erklärungstext (`#   KEY=…`) bleiben unberührt.

**4. Hinweis „eigene Partition“ per `findmnt`.** Die Prüfung, ob der
Storage auf einer eigenen Platte/Partition liegt, hatte `/mnt` fest
eingebaut; ein anderer `STORAGE_DIR` wurde falsch beurteilt. Jetzt vergleicht
das Script per `findmnt`, ob `STORAGE_DIR` auf demselben Dateisystem wie `/`
liegt.

**5. Richtige URL in der Zusammenfassung.** Statt immer
`http://<erste Netzwerk-IP>:PORT` zeigt die Zeile „URL“ jetzt die
öffentliche Adresse (`OXICLOUD_BASE_URL`) bzw. bei nur lokal lauschendem
Dienst `127.0.0.1 (nur lokal)`.

**6. Schrittübersicht** zeigt bei „nur Migration“ kein führendes Komma mehr.

**7. Zusammenspiel mit oxicloud-envedit.** Ist der Editor installiert, stellt
das Script nach jedem Lauf dessen Leserechte (ACL) auf `.env` und
`example.env.de` sicher, und die Zusammenfassung zeigt seine Adresse:

```
 .env-Editor:       https://192.168.1.53:8095 (active)
```

Editor und Script nutzen dieselbe Sperrdatei
(`/var/run/oxicloud-install.lock`) — sie schreiben die `.env` nie
gleichzeitig. Ändert der Editor `ENV_LANGUAGE` in `install.conf`, bleibt die
Datei root-only (600), sodass das Script sie weiterhin lädt.

---

## Neuerungen in 1.29

### Reverse Proxy auf einem anderen Rechner (z. B. Nginx Proxy Manager)

**1. Neue Einstellung `REVERSE_PROXY_IPS`.** IP-Adresse(n) oder Netze des
Proxys, durch Leerzeichen getrennt (z. B. `"192.168.1.20"` oder
`"192.168.1.20 fd00::20"`). Wirkung:

- `OXICLOUD_TRUST_PROXY_CIDR` wird gesetzt: OxiCloud übernimmt die echte
  Client-IP (`X-Forwarded-For`) nur von diesen Adressen. Ohne das gelten
  Rate-Limits und Kontosperren für alle Benutzer gemeinsam (alle kommen
  scheinbar vom Proxy), und im Log stehen keine echten Client-IPs.
- Mit `RESTRICT_PORT_TO_PROXY=true` (Standard) ist der OxiCloud-Port im Netz
  **nur** für diese Adressen erreichbar. Dafür legt das Script eine eigene
  nftables-Tabelle `inet oxicloud_guard` an, die ausschließlich diesen Port
  betrifft — SSH und andere Firewall-Regeln bleiben unberührt. Die Unit
  `oxicloud-port-guard.service` lädt sie bei jedem Start vor OxiCloud.
  Lokale Zugriffe (`lo`) bleiben erlaubt.

Leer = kein Proxy; dann wird nichts davon eingerichtet bzw. ein früher
eingerichteter Port-Schutz wieder entfernt.

**2. Erreichbarkeit wird anhand der wirksamen `.env` geprüft.** Bisher gab
es nur bei `ENV_OVERRIDE_SERVER_HOST=0.0.0.0` einen Hinweis — der Standard
der `example.env` ist aber `0.0.0.0`, der Port war also ohne jede Warnung im
ganzen Netz offen. Neue Warnungen (auch in der Zusammenfassung):

- Port im ganzen Netz offen, ohne Proxy-Beschränkung
- `OXICLOUD_BASE_URL` fehlt (Anmeldung über die Domain schlägt fehl)
- `OXICLOUD_BASE_URL` beginnt hinter dem Proxy mit `http://` (Cookies nicht `Secure`)
- Proxy auf anderem Rechner, OxiCloud lauscht aber nur auf `127.0.0.1`

**3. Bugfix Health-Check.** Er wurde bei jedem `ENV_OVERRIDE_SERVER_HOST`
außer `0.0.0.0`/`::` übersprungen — auch bei `127.0.0.1`. Jetzt wird immer
geprüft, und zwar auf der Adresse, auf der OxiCloud tatsächlich lauscht
(`0.0.0.0` → `127.0.0.1`, `::` → `[::1]`, feste IP → diese IP).

**4. `OXICLOUD_PORT` wirkt jetzt auch in der `.env`.** Der Wert wird als
`OXICLOUD_SERVER_PORT` geschrieben; bisher wirkte eine Änderung nur auf den
Health-Check.

---

## Neuerungen in 1.28

### Neuer Ablauf, Konfigurationsdatei, ruhigere Läufe, Fortschritt

**1. Bauen bei laufendem Dienst.** Gebaut wird jetzt, während der alte Dienst
unverändert weiterläuft. Erst danach: Dienst stoppen → DB-Backup (nur bei
ausstehenden Migrationen) → Migration → auf das neue Release umschalten →
starten → Health-Check. Bisher lief die Migration **vor** dem (oft 20–40
Minuten langen) Build: Die alte Binary arbeitete so lange auf dem neuen
Schema, und ein fehlgeschlagener Build hinterließ eine migrierte Datenbank
mit alter Binary. Der Build braucht keine Datenbank; `DATABASE_URL` ist beim
Build nur noch ein Platzhalter ohne Passwort.

**2. Releases sind Verzeichnisse.**
`releases/<commit>[-plugins]-<zeit>/` enthält Binary, Frontend
(`static-dist`), Themes und Migrationen. Der Dienst läuft aus `current/`
(WorkingDirectory). Ein Rollback stellt damit Binary **und** passendes
Frontend wieder her. Beim ersten Lauf mit 1.28 wird ein vorhandener, zum
Commit passender Build ohne Neukompilieren ins neue Format übernommen.

**3. Rollback nach einer Migration.** OxiCloud verweigert den Start, wenn die
Datenbank Migrationen enthält, die die Binary nicht kennt — ein reines
Binary-Rollback hilft dann nicht. Neu: `AUTO_RESTORE_DB_ON_ROLLBACK`
(Standard `false`). Bei `true` wird die betroffene Datenbank umbenannt (nicht
gelöscht), das Backup von unmittelbar vor der Migration eingespielt und
danach auf `current-good` zurückgerollt. Bei `false` gibt das Script die
genauen Befehle dafür aus.

**4. Konfigurationsdatei `/etc/oxicloud/install.conf`** (root, 600). Sie wird
beim ersten Lauf aus dem Konfigurationsblock des Scripts erzeugt; danach
gelten **ihre** Werte. Ein Script-Update ist damit nur noch „Datei
austauschen“. Neue Einstellungen späterer Versionen ergänzt das Script samt
Erklärung automatisch. Werte aus einem älteren Script übernehmen:

```bash
sudo bash install-oxicloud.sh --import-config /pfad/zum/alten/install-oxicloud.sh
```

Die Datei wird nur geladen, wenn sie root gehört und für niemanden sonst
beschreibbar ist (sie wird als root eingelesen).

**5. Ruhigere Läufe.** Node-/Rust-Updates und `apt-get update` nur noch, wenn
ohnehin gebaut wird. Ein neues Rust-Release erzwingt keinen kompletten
Neubau mehr (`REBUILD_ON_TOOLCHAIN_UPDATE`, Standard `false`). `pg_dump` nur
noch bei ausstehenden Migrationen — bisher lief es bei jedem Lauf, und nach
`DB_BACKUP_KEEP` Läufen ohne Änderung war das wichtige Backup vor der letzten
Migration wegrotiert. Der Storage-Pfad wird nicht mehr bei jedem Lauf per
`chown -R` durchlaufen. Speicherplatz-Abbruch nur noch bei anstehendem Build.

**6. Fortschrittsanzeige.** Schritte `[n/8]` mit Dauer, Zeitübersicht am Ende,
Dauer des letzten Laufs bei langen Schritten (`/etc/oxicloud/.phase-times`).
Im Terminal zeigt der Build eine mitlaufende Zeile (Crates, aktuelles Crate,
Laufzeit); das Log bleibt vollständig und frei von Steuerzeichen.
`PROGRESS=auto|on|off`.

**7. Backups unter `/var/backups/oxicloud`** (`BACKUP_DIR`) statt unter
`/etc/oxicloud` — `/etc` wird oft versioniert (etckeeper) oder mitgesichert.
Vorhandene Backups werden einmalig verschoben.

**8. Abbruch bei gestopptem Dienst.** Bricht der Lauf ab, nachdem das Script
den Dienst gestoppt hat, versucht der EXIT-Trap ihn wieder zu starten.

**9. Sonstiges.** `runuser` statt `sudo` (Paket `sudo` wird nicht mehr
benötigt), Aufrufoptionen `--dry-run` / `--import-config` / `--help`,
`STORAGE_DIR` ist einstellbar, die Zusammenfassung unterscheidet zwischen
„aktualisiert“ und „unverändert“.

---

## Neuerungen in 1.27

### Security- und Robustheits-Review

**Sicherheit**

1. Das DB-Passwort steht nicht mehr in der Zusammenfassung und damit nicht
   mehr im Install-Log. Das Log ist nur noch für root lesbar (600, auch nach
   logrotate). **Achtung:** Ältere Logs enthalten das Passwort noch — das
   Script weist beim ersten Lauf darauf hin und nennt die Befehle zum
   Bereinigen und Erneuern.
2. Das DB-Passwort taucht nicht mehr in Prozess-Kommandozeilen auf (`ps`,
   `/proc/*/cmdline`): `CREATE/ALTER ROLE` gehen per stdin an `psql`,
   `DATABASE_URL` wird für Migration und Build per stdin übergeben.
3. systemd-Unit: Der Dienst darf nur noch in den Storage-Pfad schreiben
   (`ReadWritePaths` ohne `OXICLOUD_HOME`). Vorher konnte ein kompromittierter
   Dienst seine eigene Binary, den Quellcode und die Rust-Toolchain verändern.
4. Zusätzliche systemd-Härtung (`SERVICE_HARDENING`, Standard `true`). Ändert
   sich die Unit, wird der Dienst neu gestartet und geprüft; antwortet er
   danach nicht, wird die vorherige Unit automatisch wiederhergestellt.
5. NodeSource ohne `curl | bash`: Repository und Signaturschlüssel werden
   direkt eingerichtet (`signed-by`, apt prüft die Signatur).
6. Build-Fallback bei veralteter `Cargo.lock` nur noch, wenn cargo wirklich
   „--locked was passed“ meldet, und ohne `cargo generate-lockfile` (das hob
   alle Abhängigkeiten ungeprüft auf die neueste Version). Stattdessen
   ergänzt ein Build ohne `--locked` nur das Fehlende; `Cargo.lock` wird
   danach zurückgesetzt.
7. Webhook-Text wird per `jq` korrekt als JSON kodiert; `sqlx-cli` wird mit
   `--locked` installiert.

**Fehler**

8. `set_env_var()`: Werte mit `#` (z. B. URL mit Fragment) ließen `sed`
   scheitern. Jetzt `awk`, Schlüssel und Wert kommen über die Umgebung.
9. „ABBRUCH: unerwarteter Fehler“ erschien fälschlich auch bei gewollten
   Abbrüchen nach einer fehlgeschlagenen Migration.
10. RAM wird gerundet (eine 16-GB-Maschine galt bisher als „15 GB“).
11. Build-Swap: eigene Datei (`/opt/oxicloud-build.swap`) statt `/swapfile`,
    kein `/etc/fstab`-Eintrag mehr. Vorher konnte ein vorhandener, inaktiver
    `/swapfile` samt fstab-Eintrag überschrieben und gelöscht werden.
    Funktioniert jetzt auch auf btrfs; schlägt `swapon` fehl, wird ohne Swap
    weitergebaut.
12. Schlägt das Tarball-Backup vor dem Leeren von `OXICLOUD_HOME` fehl, bricht
    das Script ab, statt trotzdem zu löschen.

---

> **Hinweis zu den folgenden Abschnitten (1.11–1.26):** Sie beschreiben den
> Stand der jeweiligen Version und bleiben zur Nachvollziehbarkeit erhalten.
> Einiges ist inzwischen überholt — z. B. liegen Backups seit 1.28 unter
> `/var/backups/oxicloud`, Einstellungen in `/etc/oxicloud/install.conf`, und
> `sudo` wird seit 1.28 nicht mehr benötigt. Maßgeblich für den aktuellen
> Stand sind die Abschnitte ab „Voraussetzungen“ weiter unten.

## Neuerung in 1.26

### `.env`-Stand und Übersetzungshinweis in der Zusammenfassung

Die Zusammenfassung am Ende enthält jetzt zwei zusätzliche Zeilen:

```
 .env-Abgleich:     keine Änderungen erforderlich (vollständig)
 .env-Sprache:      de (Vorlage example.env.de)
```

Mögliche Werte für **`.env-Abgleich`**:

| Anzeige | Bedeutung |
|---|---|
| `keine Änderungen erforderlich (vollständig)` | alle Variablen der Vorlage sind schon in der `.env` |
| `N neue Variable(n) ergänzt` | neue Variablen wurden angehängt |
| `…, davon M noch nicht übersetzt` | M davon kamen mit englischem Text, weil die Übersetzung sie noch nicht kennt |
| `auf Sprache 'de' umgebaut (alle Werte erhalten, geprüft)` | einmaliger Umbau nach Setzen/Ändern von `ENV_LANGUAGE` |
| `neu angelegt` | Erstinstallation |
| `nicht abgeglichen (keine Vorlage gefunden)` | keine `example.env` im Repository |

**`.env-Sprache`** zeigt die verwaltete Sprache und die verwendete Vorlage,
oder „nicht verwaltet“, wenn `ENV_LANGUAGE` leer ist.

**Hinweis bei geänderter Vorlage:** Das Script merkt sich eine Prüfsumme der
`example.env` aus dem Repository (`/etc/oxicloud/.env-template.sha256`). Ist
eine Sprache eingestellt und hat sich die Vorlage seit dem letzten Lauf
geändert – oder kennt die Übersetzung Variablen des Repositorys noch nicht –,
erscheint am Ende z. B.:

```
Hinweis: example.env im OxiCloud-Repository hat sich seit dem letzten Lauf geändert.
         2 Variable(n) sind in example.env.de noch nicht übersetzt:
           OXICLOUD_NEUE_OPTION
           OXICLOUD_NOCH_EINE
         Empfehlung: die aktuelle Vorlage übersetzen lassen
           /opt/oxicloud/example.env
         und die Übersetzung ablegen als
           /etc/oxicloud/example.env.de
         Bis dahin werden neue Variablen mit englischem Text ergänzt.
```

Ändern sich nur Erklärungstexte (keine neuen Variablen), heißt es „Alle
Variablen sind übersetzt, aber Erklärungstexte können sich geändert haben“.
Der Hinweis „hat sich geändert“ erscheint einmal pro Änderung; fehlen
Übersetzungen, bleibt der Hinweis „nicht auf dem Stand des Repositorys“
bei jedem Lauf sichtbar, bis die Übersetzung nachgezogen ist.

Nach dem Ablegen einer neuen Übersetzung baut das Script die `.env` **nicht**
erneut um – bereits ergänzte englische Blöcke bleiben stehen. Wer sie durch
die deutschen ersetzen möchte: die englischen Blöcke unter
„[noch nicht übersetzt …]“ aus der `.env` löschen (Werte vorher notieren,
falls geändert) und das Script erneut ausführen; die Variablen werden dann
mit deutschem Text ergänzt.

---

## Fix in 1.25

### Script endete still nach „Basis-Abhängigkeiten sind vorhanden“

**Symptom:** Der Lauf hörte direkt nach dieser Zeile auf – ohne Fehlermeldung,
ohne Zusammenfassung, OxiCloud wurde weder geprüft noch aktualisiert.

```
==> Verifiziere, dass die Basis-Programme tatsächlich verfügbar sind...
    Basis-Abhängigkeiten sind vorhanden (Node/npm/cargo werden weiter unten installiert/geprüft).
root@DietPi:/opt#
```

**Ursache:** Die Selbstprüfung auf eine neuere Script-Version lädt die
Fassung von GitHub und suchte darin mit `printf … | grep -m1` nach der
Versionszeile. `grep -m1` beendet sich nach dem ersten Treffer; ist der
Text größer als der Pipe-Puffer (64 KB), bekommt `printf` ein `SIGPIPE`.
Mit `set -o pipefail` gilt das als Fehler, und `set -e` beendet das Script –
kommentarlos mit Exit-Code 141. Aufgetreten ist das, seit das Script selbst
größer als 64 KB ist (ab 1.21/1.22 auf GitHub).

**Behoben:** Die Versionszeile wird jetzt per Here-String gesucht (keine
Pipe, kein `SIGPIPE`). Dieselbe Falle steckte in der Auswertung einer
fehlgeschlagenen Migration (ohne Treffer endete das Script still, statt die
eigentliche Fehlermeldung zu zeigen) – ebenfalls behoben.

**Neu:** Bricht das Script künftig unerwartet ab, steht am Ende eine
Meldung mit Zeilennummer und Befehl, z. B.

```
==> ABBRUCH: unerwarteter Fehler in Zeile 712 (Exit-Code 1).
    Befehl: …
```

statt dass es einfach still endet.

---

## Fix in 1.24

### Ruhigere Läufe, wenn nichts ansteht

**1. Paketprüfung erkennt virtuelle Pakete.** Bisher meldete das Script bei
jedem Lauf

```
Fehlende Pakete werden installiert: postgresql-contrib
```

und führte `apt-get update` und `apt-get install` aus – ohne dass danach
etwas installiert wurde. Grund: Unter Debian 13 ist `postgresql-contrib` ein
*virtuelles* Paket, das vom Paket `postgresql` bereitgestellt wird
(„Provides“). `dpkg -s postgresql-contrib` findet dafür keinen Eintrag, apt
selbst weiß aber, dass `postgresql` den Bedarf deckt („postgresql is
already the newest version“). Jetzt gilt ein Paket auch dann als vorhanden,
wenn ein installiertes Paket es bereitstellt. Nachprüfen lässt sich das mit
`dpkg-query -W -f='${Provides}\n' postgresql`.

**2. Ressourcen-Hinweis nur noch beim Bauen.** Der große Kasten
„Ressourcenbedarf zum Kompilieren“ samt ACHTUNG-Warnung erschien bisher bei
jedem Lauf, auch wenn gar nichts gebaut wurde. Jetzt steht am Anfang nur
noch eine Zeile, z. B.

```
==> Ressourcen: 2 CPU-Kern(e), ca. 3 GB RAM, ca. 22 GB frei unter /opt (für einen Neubau knapp - Hinweis folgt nur, falls gebaut wird)
```

Der ausführliche Hinweis kommt erst, wenn ein Neubau tatsächlich ansteht
(neuer Commit, neue Rust-Version, geänderte Build-Features) – direkt vor
dem Anlegen des Swapfiles und dem Build. Der harte Abbruch bei kritisch
wenig Speicherplatz (`DISK_ABORT_THRESHOLD_GB`) greift unverändert schon am
Anfang.

---

## Fix in 1.23

### Update-Hinweis nur noch bei einer neueren Version auf GitHub

**Das Problem:** Nach dem Hochladen einer neuen Script-Version auf GitHub
meldete das Script trotzdem z. B.

```
Hinweis: Für install-oxicloud.sh liegt auf GitHub eine andere Version vor
         (lokal: 1.22, dort auf 'main': 1.20).
```

Zwei Ursachen: Der Vergleich prüfte nur auf *ungleich*, meldete also auch
eine **ältere** Version auf GitHub. Und das Ergebnis des letzten echten
Checks lag bis zu `UPDATE_CHECK_INTERVAL_HOURS` (Standard 24 Stunden) im
Cache `/etc/oxicloud/.update-check-install-oxicloud` – nach einem lokalen
Update wurde also noch ein Tag lang der alte GitHub-Stand angezeigt.

**Jetzt:**

- Versionen werden der Größe nach verglichen (`sort -V`, also auch
  `1.9` < `1.10`). Der Hinweis erscheint nur, wenn die Version auf GitHub
  **neuer** ist.
- Ist die lokale Version neuer (noch nicht hochgeladen, oder GitHub liefert
  die neue Datei erst nach einigen Minuten aus), gibt es nur eine kurze
  Info-Zeile im Lauf, keinen Hinweis in der Zusammenfassung.
- Der Cache merkt sich zusätzlich die lokale Version des letzten Checks.
  Wurde das Script seitdem aktualisiert, wird sofort neu geprüft. Ältere
  Cache-Dateien werden dabei automatisch erneuert.

---

## Neuerung in 1.22

### Sprache der `.env` wählen: `ENV_LANGUAGE`

Die Erklärungstexte in `/etc/oxicloud/.env` stammen aus der Vorlage
`example.env` des Repositorys und sind englisch. Mit der neuen Einstellung
`ENV_LANGUAGE` im Konfigurationsblock lässt sich die Sprache wählen:

| Wert | Wirkung |
|---|---|
| `""` (Standard) | wie in 1.21: `.env` wird nicht umgebaut, fehlende Variablen kommen mit englischem Text dazu |
| `"de"` | deutsche `.env` – Vorlage ist `ENV_TEMPLATE_DIR/example.env.de` |
| `"en"` | englische `.env` im Aufbau der `example.env` des Repositorys |

**Einrichten (Deutsch):**

1. Die deutsche Vorlage `example.env.de` nach `/etc/oxicloud/example.env.de`
   kopieren (Standard für `ENV_TEMPLATE_DIR` ist `/etc/oxicloud`). Dort
   überschreibt sie kein Update – anders als die `example.env` im
   Programmordner `/opt/oxicloud`, die bei jedem `git reset` erneuert wird.
2. Im Konfigurationsblock `ENV_LANGUAGE="de"` setzen.
3. Script wie gewohnt ausführen (vorher Snapshot).

**Was beim ersten Lauf passiert – einmaliger Umbau:**

- Die bestehende `.env` wird im Aufbau der deutschen Vorlage neu
  geschrieben: deutsche Abschnitte, deutsche Erklärungen, dieselbe
  Reihenfolge wie die Vorlage.
- **Eigene Werte bleiben erhalten:** Für jede Variable wird die eigene
  Zeile aus der bisherigen `.env` an ihre Stelle in der Vorlage gesetzt –
  aktiv, wenn sie aktiv war, auskommentiert, wenn sie auskommentiert war.
  Kommt eine Variable in der Vorlage mehrfach vor (Beispielzeilen), wird
  nur die erste ersetzt; weitere werden nie zusätzlich aktiv.
- Variablen der bisherigen `.env`, die die Vorlage nicht kennt (eigene
  Variablen, ältere Namen), kommen gesammelt ans Ende unter
  „Weitere Einstellungen aus der bisherigen .env".
- Blöcke der Vorlage, deren Variable es im Repository nicht mehr gibt und
  die in der `.env` nicht vorkommt, entfallen.
- **Prüfung:** Vor dem Schreiben vergleicht das Script die wirksamen
  Einstellungen (so, wie systemd die `.env` liest: letzte aktive Zeile je
  Variable gewinnt) vorher und nachher. Würde sich auch nur ein bisher
  wirksamer Wert ändern, bricht der Umbau ab, nennt die betroffene
  Variable (ohne Wert) und die `.env` bleibt unverändert. Neu wirksam
  werden dürfen nur Standardwerte der Vorlage für Variablen, die vorher gar
  nicht gesetzt waren – genau wie bei einer Neuinstallation; das Script
  nennt sie.
- Vorher wird wie immer eine Zeitstempel-Kopie unter
  `/etc/oxicloud/backups/` angelegt.
- Eine Markierungszeile ganz oben merkt sich die Sprache:
  `# install-oxicloud.sh: env-language=de`

**Bei jedem weiteren Lauf** wird nicht mehr umgebaut, sondern nur ergänzt:
Bringt eine neue OxiCloud-Version neue Variablen mit, kommen sie mit dem
deutschen Text aus `example.env.de` dazu. Gibt es für eine Variable noch
keine Übersetzung, kommt sie mit dem englischen Text aus dem Repository
dazu, markiert mit
`# [noch nicht übersetzt - Text aus der englischen Vorlage des Repositorys]`.
Maßgeblich dafür, welche Variablen es gibt, ist immer die `example.env` des
Repositorys.

**Sprache wechseln:** `ENV_LANGUAGE` ändern und das Script ausführen. Weil
die Markierung nicht mehr passt, wird die `.env` erneut umgebaut – mit
derselben Prüfung. `ENV_LANGUAGE=""` lässt eine bereits umgebaute `.env`
einfach so, wie sie ist.

**Neuinstallation:** Mit `ENV_LANGUAGE="de"` wird die `.env` direkt aus der
deutschen Vorlage angelegt (plus noch nicht übersetzte Variablen).

**Zu beachten:** Eigene Kommentarzeilen, die man selbst in die `.env`
geschrieben hat, übernimmt der Umbau nicht – nur die Variablenzeilen. Die
alte Fassung liegt im Backup-Ordner.

Nebenbei behoben: Bei einer **leeren** `.env` hat der Abgleich aus 1.21 die
Vorlage nicht richtig erkannt (awk-Eigenheit bei leeren Dateien). Das ist
jetzt korrigiert.

---

## Neuerung in 1.21

### `.env` wird vollständig mit der Vorlage abgeglichen – auch optionale Variablen

**Das Problem:** Bei einer bereits bestehenden `.env` hat das Script bisher
nur **aktive** Zeilen der Vorlage (`VARIABLE=wert`) übernommen. In der
aktuellen `example.env` von OxiCloud sind aber nur rund 10 Variablen aktiv;
die übrigen rund 170 Einstellungen stehen dort **auskommentiert**
(`#VARIABLE=wert`), jeweils mit einem Erklärungstext darüber. Kommentarzeilen
hat der Abgleich komplett übersprungen. Dadurch kamen diese optionalen
Einstellungen nie in die `.env` – man sah dort also gar nicht, welche
Möglichkeiten es gibt, und neue Optionen späterer OxiCloud-Versionen
tauchten nie auf. Außerdem kannte das Script nur den Dateinamen
`example.env` und brach ab, wenn die Vorlage fehlte.

**Jetzt:**

- Die Vorlage wird unter `example.env`, `.env.example` und `env.example`
  gesucht (in dieser Reihenfolge). Fehlt sie ganz, gibt es nur einen
  Hinweis; bei einer Erstinstallation wird dann eine leere `.env` angelegt,
  in die das Script die nötigen Werte (`DATABASE_URL` usw.) wie bisher
  selbst einträgt.
- Jede Variable der Vorlage, die in der `.env` **weder aktiv noch
  auskommentiert** vorkommt, wird **zusammen mit ihrem Erklärungstext**
  angehängt – und zwar genau in der Form wie in der Vorlage:
  - aktive Variablen bleiben aktiv, **auch wenn der Wert leer ist**,
  - auskommentierte bleiben auskommentiert und haben damit keine Wirkung.

  Das Ergebnis entspricht damit dem, was eine Neuinstallation (Kopie der
  Vorlage) ergeben würde.
- **Bestehende Werte werden nie verändert.** Eine Variable gilt als
  vorhanden, wenn sie aktiv (`VARIABLE=…`, auch `export VARIABLE=…`) oder
  auskommentiert (`#VARIABLE=…`, `# VARIABLE=…`) in der `.env` steht. Wer
  eine Option bewusst auskommentiert hat, bekommt sie also nicht noch
  einmal angehängt.
- Der ergänzte Teil steht am Ende der `.env` unter einer Überschrift mit
  Datum und dem Hinweis, dass auskommentierte Zeilen optional sind und zum
  Aktivieren nur das `#` entfernt werden muss. Vorher wird wie gewohnt
  eine Zeitstempel-Kopie der `.env` angelegt (`backup_file()`).
- Die Ausgabe nennt die Anzahl der ergänzten Variablen, getrennt nach
  aktiv und auskommentiert, und listet die aktiv ergänzten mit Namen auf.
  Mit `DRY_RUN=true` sieht man vorher, was ergänzt würde.
- Ein zweiter Lauf ergänzt nichts doppelt und meldet „`.env` ist
  vollständig".

**Technisch:** Der Abgleich läuft über ein kleines POSIX-`awk`-Programm
(funktioniert auch mit `mawk`, wie es auf DietPi/Debian-Minimal üblich
ist). Als Erklärungstext gilt der zusammenhängende Kommentarblock direkt
über der Variablen bis zur vorherigen Leerzeile; Abschnittsüberschriften
der Vorlage werden nicht mitkopiert. Windows-Zeilenenden (CRLF) in der
Vorlage werden entfernt.

**Beim ersten Lauf mit 1.21** werden bei einer älteren Installation einmalig
viele Variablen ergänzt (bei der aktuellen Vorlage typischerweise gut 160,
fast alle davon auskommentiert). Das ist gewollt. Die aktiv ergänzten
entsprechen den Standardwerten einer Neuinstallation; `DATABASE_URL`,
`OXICLOUD_DB_CONNECTION_STRING`, `OXICLOUD_STORAGE_PATH` und
`OXICLOUD_STATIC_PATH` setzt das Script direkt danach wie bisher auf die
richtigen Werte.

---

## Neuerung in 1.20

### Umgang mit nachträglich geänderten, bereits angewendeten Migrationen

Da dieses Script standardmäßig ungepinnt dem `main`-Branch folgt (siehe
`OXICLOUD_VERSION_PIN`), kann es vorkommen, dass Upstream eine Migration
nachträglich ändert, die bei euch **bereits erfolgreich angewendet**
wurde — z. B. ein reiner Performance-Rewrite einer als idempotent
nachgewiesenen Migration. `cargo sqlx migrate run` bricht in diesem Fall
absichtlich ab:

```
error: migration 20261017000002 was previously applied but has been modified
```

Das ist **kein Bug**, sondern der eingebaute Schutzmechanismus von sqlx
gegen unbemerkt veränderte Migrationshistorien — ob eine geänderte
Migration wirklich nur ein harmloser Rewrite war oder tatsächlich die
Semantik geändert hat, lässt sich nicht automatisch beurteilen. Das
Script hat diesen Fehler bisher unverändert durchgereicht: Abbruch,
manuelle Prüfung und ggf. manuelles Löschen des Tracking-Eintrags nötig.

Neu ist der Konfigurationsschalter `AUTO_REPAIR_MODIFIED_MIGRATIONS`
(Standard `false`):

- **`false` (Standard, unverändertes Verhalten):** Das Script erkennt den
  Fall, gibt eine ausführliche Warnung mit der betroffenen
  Migrationsversion und einer konkreten Handlungsanweisung aus und
  bricht dann wie bisher ab:

  ```
  WARNUNG: Migration 20261017000002 wurde bereits angewendet, ihr Inhalt
  wurde seitdem aber geändert (sqlx-Checksummen-Mismatch). Das passiert, weil
  dieser Lauf ungepinnt dem main-Branch folgt (OXICLOUD_VERSION_PIN="") und
  Upstream eine bereits ausgelieferte Migration nachträglich umgeschrieben hat.
  Empfehlung: OXICLOUD_VERSION_PIN im Konfigurationsblock auf einen festen
  Release-Tag setzen, damit das künftig nicht mehr passiert.

  AUTO_REPAIR_MODIFIED_MIGRATIONS ist false (Standard): kein automatischer
  Eingriff. Bitte manuell prüfen, ob die Änderung an der Migrationsdatei
  tatsächlich nur ein sicherer/idempotenter Rewrite ist (Diff der Migration
  gegen den vorherigen Stand ansehen), dann ggf. von Hand beheben mit:
    sudo -u postgres psql -d 'oxicloud' \
      -c "DELETE FROM _sqlx_migrations WHERE version = 20261017000002;"
  und das Script erneut ausführen. Alternativ AUTO_REPAIR_MODIFIED_MIGRATIONS=true
  setzen, falls dieser Fall künftig automatisch behoben werden soll.
  ```

- **`true`:** Das Script parst die betroffene Migrationsversion
  automatisch aus der sqlx-Fehlermeldung, löscht **gezielt nur ihren**
  Eintrag in `_sqlx_migrations` und führt `cargo sqlx migrate run`
  danach einmal automatisch erneut aus — die Migration läuft dann mit
  ihrem neuen Inhalt. Das ohnehin schon vor jeder Migration angelegte
  DB-Backup (siehe `DB_BACKUP_KEEP`) existiert zu diesem Zeitpunkt
  bereits und dient dabei als Absicherung nach unten.

Wichtig, was **unverändert** bleibt:

- Jede **andere** Art von Migrationsfehler (z. B. ein echter SQL-Fehler in
  einer neuen Migration) wird weiterhin unverändert durchgereicht — das
  Script bricht wie bisher mit dem ursprünglichen Exit-Code ab, unabhängig
  vom Stand von `AUTO_REPAIR_MODIFIED_MIGRATIONS`.
- `AUTO_REPAIR_MODIFIED_MIGRATIONS=true` behebt nur das **Symptom**. Der
  eigentlich robustere Weg gegen dieses Szenario bleibt,
  `OXICLOUD_VERSION_PIN` auf einen festen Release-Tag zu setzen — Upstream
  ändert Migrationen in bereits veröffentlichten Tags praktisch nie mehr
  nachträglich. Die Warnmeldung empfiehlt das deshalb unabhängig davon,
  wie `AUTO_REPAIR_MODIFIED_MIGRATIONS` gesetzt ist.
- `AUTO_REPAIR_MODIFIED_MIGRATIONS` hat außerhalb dieses einen Fehlerbilds
  keinerlei Effekt — bei erfolgreicher Migration oder einem anderen Fehler
  ändert sich am Ablauf nichts.

**Wann `true` sinnvoll ist:** Nur, wenn ihr bewusst darauf vertraut, dass
nachträgliche Änderungen von Upstream an bereits angewendeten Migrationen
bei diesem Projekt ausschließlich sichere/idempotente Rewrites sind (z. B.
reine Performance-Optimierungen ohne Semantikänderung) — z. B. für
unbeaufsichtigte Cron-Läufe, bei denen ein Abbruch mangels manueller
Prüfung ohnehin nur zu einem veralteten, aber laufenden Dienst führen
würde. Für produktive Instanzen mit hohen Anforderungen an Nachvollziehbarkeit
ist `OXICLOUD_VERSION_PIN` auf einen festen Tag in Kombination mit dem
Standardverhalten (`false`) der robustere Ansatz.

Der Zusammenfassungsblock am Scriptende zeigt seit 1.20 zusätzlich an, ob
`AUTO_REPAIR_MODIFIED_MIGRATIONS` aktiviert ist.

---

## Neuerung in 1.19

### Update-Hinweis erscheint jetzt zusätzlich im finalen Zusammenfassungsblock

Der Hinweis auf eine neuere Script-Version (siehe „Neuerung in 1.16")
stand bisher nur mitten im scrollenden Lauf-Output, direkt nach dem
Preflight-Check:

```
==> Verifiziere, dass die Basis-Programme tatsächlich verfügbar sind...
    Basis-Abhängigkeiten sind vorhanden (...).

Hinweis: Auf GitHub liegt eine andere Version von install-oxicloud.sh
         (lokal: 1.17, dort auf 'main': 1.18).
         https://github.com/roswitina/oxicloud-install

==> Node.js-Version ist festgenagelt auf ...
```

Bei einem normalen, mehrere Minuten dauernden Durchlauf (Node/Rust-Update,
Build, Migration, ...) scrollt diese Zeile schnell aus dem sichtbaren
Bereich heraus. Im finalen Zusammenfassungsblock am Scriptende — dem Teil,
den man tatsächlich anschaut, weil dort URL, aktives Release,
DB-Passwort etc. stehen — tauchte der Hinweis bisher nicht mehr auf. Ohne
konkreten Anlass, extra ins Install-Log zu schauen, ging er damit leicht
unter (siehe die entsprechende Rückfrage weiter oben in diesem Gespräch).

Der Hinweis erscheint jetzt **zusätzlich** direkt vor dem Ende der
Zusammenfassung:

```
======================================================================
 OxiCloud wurde installiert und gestartet.
 ...
 Logs (Installation): /var/log/oxicloud-install.log
======================================================================

Hinweis: Für install-oxicloud.sh liegt auf GitHub eine andere Version vor
         (lokal: 1.17, dort auf 'main': 1.18).
         https://github.com/roswitina/oxicloud-install
```

**Wichtig, damit das auch an Tagen funktioniert, an denen gar nicht
tatsächlich geprüft wird:** Der eigentliche GitHub-Abruf läuft weiterhin
höchstens alle `UPDATE_CHECK_INTERVAL_HOURS` (Standard 24, siehe „Neuerung
in 1.16"). Damit der Hinweis in der Zusammenfassung nicht nur an dem einen
Tag erscheint, an dem der Abruf tatsächlich stattfand, speichert die
Cache-Datei `/etc/oxicloud/.update-check-install-oxicloud` jetzt in einer
zweiten Zeile zusätzlich die zuletzt bekannte Remote-Version (Zeile 1 =
Zeitstempel, unverändertes Format). Wurde der Abruf in einem Lauf wegen
des Intervalls übersprungen, aber der letzte tatsächliche Check hatte
schon eine neuere Version gefunden, erscheint der Hinweis trotzdem — bis
entweder lokal aktualisiert wird oder ein neuer echter Check dieselbe
(dann aktuelle) Version bestätigt und den Cache-Eintrag überschreibt.

Kein Verhalten ändert sich, wenn `CHECK_FOR_UPDATES=false` gesetzt ist
oder ohnehin keine neuere Version gefunden wird — die zusätzliche Zeile
im Abschlussblock erscheint nur, wenn es tatsächlich etwas zu melden gibt.

---

## Neuerungen in 1.18

Dreizehn Verbesserungen aus einer weiteren Review-Runde — drei davon
echte Bugfixes, der Rest Härtung und ein neuer Simulationsmodus.

### 1. Bugfix: `latest`-Release-Ermittlung gegen fehlschlagenden curl abgesichert

`resolve_target_ref()` (nur relevant bei `OXICLOUD_VERSION_PIN="latest"`)
rief `api.github.com` unter `set -e -o pipefail` auf, **ohne** die Pipe
gegen einen fehlschlagenden `curl` abzusichern — anders als die analoge,
bereits in 1.11 gefixte Node-LTS-Ermittlung. Schlug der Aufruf fehl (kein
Internet, GitHub down, Rate-Limit), brach die Pipe sofort und
**stillschweigend** ab; die eigentlich vorgesehene Fehlermeldung
(„Konnte neuestes GitHub-Release nicht ermitteln") wurde nie erreicht.
Jetzt mit `|| true` abgesichert, analog zum 1.11-Fix — die bestehende
Fehlerbehandlung greift wie ursprünglich vorgesehen, inklusive eines
neuen Hinweises auf `GITHUB_TOKEN` (siehe Punkt 3) als mögliche Ursache.

### 2. Dependency-Verifizierung deutlich nach vorne verschoben

Der Block „Verifiziere, dass alle benötigten Programme tatsächlich
verfügbar sind" (git, curl, jq, openssl, psql) lief bisher **nach** dem
DB-Backup und `cargo sqlx migrate run` — beide setzen `psql` bzw. `cargo`
bereits voraus. Fehlte eines der Basis-Tools trotz Preflight, scheiterte
der Lauf an dieser Stelle mit einem unklaren Fehler mitten in der
DB-Logik, statt mit der eigentlich vorgesehenen klaren Meldung. Die
Basis-Verifizierung (`git`, `curl`, `jq`, `openssl`, `psql`) läuft jetzt
direkt nach dem Preflight-Check; die Verifizierung von `node`/`npm`/`cargo`
folgt weiterhin nach deren Installation/Update, aber weiterhin **vor** dem
eigentlichen Build.

### 3. Optionales `GITHUB_TOKEN`

Neue Konfigurationsvariable `GITHUB_TOKEN` (leer = Standard, anonyme
Aufrufe). Falls gesetzt, wird sie als `Authorization: token ...`-Header an
**beide** GitHub-API-Aufrufe angehängt: den Update-Check (1.16) und die
`OXICLOUD_VERSION_PIN=latest`-Auflösung. Relevant vor allem bei häufigen
automatisierten Läufen (Cron) von derselben IP, die sonst leichter ins
anonyme GitHub-Rate-Limit (60 Requests/Stunde) laufen können — was dank
Fix 1 zwar nicht mehr hart abbricht, aber weiterhin unnötig wäre. Ein
Token ohne besondere Rechte (reines Anheben des Rate-Limits) genügt.

### 4. Swapfile wird nur noch bei tatsächlich anstehendem Rebuild angelegt

Die automatische Swapfile-Logik (OOM-Schutz beim Kompilieren) prüfte
bisher nur RAM und ob bereits Swap aktiv ist — **nicht**, ob `NEED_BUILD`
überhaupt `1` ist. Bei knappem RAM legte das Script also bei **jedem**
Lauf (auch reinen „nichts geändert"-Läufen) einen 8-GB-Swapfile per
`fallocate`+`mkswap`+`swapon` an und entfernte ihn am Ende wieder —
unnötiger I/O- und Zeitaufwand. Die Bedingung prüft jetzt zusätzlich
`NEED_BUILD -eq 1`.

### 5. Swapfile-Cleanup läuft jetzt garantiert über den EXIT-Trap

Vorher wurde ein automatisch angelegter Swapfile nur am **glücklichen**
Skriptende wieder entfernt. Brach das Script vorher ab — DB-Backup
fehlgeschlagen, Migration fehlgeschlagen, Health-Check fehlgeschlagen
(jeweils `exit 1`) — blieb der Swapfile dauerhaft aktiv und in
`/etc/fstab` eingetragen. Der bestehende `trap ... EXIT`-Mechanismus
(bisher nur für die Webhook-Benachrichtigung genutzt, jetzt
`cleanup_on_exit` statt `notify_on_failure`) räumt den Swapfile jetzt bei
**jedem** Skriptende auf, unabhängig vom Exit-Code.

### 6. Neuer `current-good`-Symlink als verlässliches Rollback-Ziel

Bisher zielte das automatische Rollback auf „das zuletzt modifizierte
**andere** Release unter `releases/`" — ohne Garantie, dass dieses Release
selbst jemals einen Health-Check bestanden hat. Bei zwei aufeinanderfolgenden
kaputten Commits konnte das Rollback also auf ein ebenfalls defektes
Release zeigen. Neu ist der Symlink `${OXICLOUD_HOME}/current-good`, der
**ausschließlich** nach einem erfolgreichen Health-Check aktualisiert wird
(`ln -sfn` auf das aktuell aktive Release). Automatisches Rollback zielt
jetzt auf `current-good` statt auf eine reine Zeitstempel-Heuristik; die
Release-Bereinigung (`KEEP_RELEASES`) nimmt `current-good` zusätzlich zu
`current` von der Löschung aus.

### 7. Health-Check akzeptiert konfigurierbare HTTP-Codes

Der Health-Check nutzte bisher `curl -fsS`, was **jeden** Nicht-2xx-Status
als „Dienst down" wertete. Antwortet OxiCloud auf `/` z. B. mit einem
Redirect (301/302) oder verlangt Auth (401), ist das trotzdem ein Beweis,
dass der Dienst lebt und antwortet — wurde vorher aber fälschlich als
Fehlschlag gewertet und hätte ein unnötiges Rollback ausgelöst. Zwei neue
Variablen steuern das jetzt:

- `HEALTH_CHECK_PATH` (Standard `"/"`) — der geprüfte Pfad
- `HEALTH_CHECK_EXPECTED_CODES` (Standard `"200 301 302 401"`) — Leerzeichen-
  getrennte Liste akzeptierter HTTP-Statuscodes

Der Check liest jetzt den tatsächlichen Statuscode
(`curl -s -o /dev/null -w '%{http_code}'`) und vergleicht ihn gegen diese
Liste, statt sich auf `curl -f` zu verlassen.

### 8. ufw-Firewall-Hinweis prüft jetzt zuerst, ob ufw aktiv ist

Der bisherige Check fragte direkt `ufw status | grep -qE "^PORT... ALLOW"`
ab. War `ufw` zwar installiert, aber **inaktiv** (`Status: inactive`),
matchte das Grep naturgemäß nicht — das Script warnte dann fälschlich vor
einem „nicht freigegebenen Port", obwohl inaktives ufw gar nichts
blockiert (der Port ist in dem Fall ohnehin offen). Der Check fragt jetzt
zuerst `ufw status | grep -q "Status: active"` ab und gibt bei inaktivem
ufw stattdessen einen allgemeineren, korrekten Hinweis aus.

### 9. Backup vor destruktivem Directory-Cleanup

War `OXICLOUD_HOME` nicht leer, aber (noch) kein Git-Repository, wurde der
Inhalt bisher kommentarlos per `rm -rf` gelöscht — im Gegensatz zum
sonstigen Vorsichtsprinzip des Scripts (Backups vor `.env`, systemd-Unit,
`/etc/fstab`). Falls `OXICLOUD_HOME` versehentlich auf ein bereits
genutztes Verzeichnis zeigt, legt das Script jetzt vorher einen Tarball
unter `/etc/oxicloud/pre-clone-backups/oxicloud-home-<timestamp>.tar.gz`
an (best effort — schlägt das Tarball-Backup selbst fehl, wird das
geloggt, der Lauf aber nicht deswegen abgebrochen).

### 10. `set_env_var()` escaped Sonderzeichen für `sed`

Die Funktion ersetzte `.env`-Werte bisher über `sed -i "s#^KEY=.*#KEY=VALUE#"`
ohne den Wert zu escapen. Enthielt `VALUE` selbst ein `&` (Sed-Sonderzeichen
im Ersetzungsteil, wird zum gesamten Match) oder das Delimiter-Zeichen `#`,
konnte das zu einer falschen Ersetzung oder einem Sed-Fehler führen — z. B.
bei einer `ENV_OVERRIDE_BASE_URL` mit Fragment oder Query-String. Der Wert
wird jetzt vor dem Einsetzen escaped (`&`, `/`, `\`).

### 11. Restriktivere Rechte auf `/etc/oxicloud`

Einzelne Dateien darin waren immer schon geschützt (`.env` 640,
`.db_password` 600, DB-Backups 600), das Verzeichnis selbst aber ohne
explizite Rechte (Standard-`umask` von `mkdir -p`). Andere lokale User
konnten damit zumindest das Directory-Listing einsehen (z. B. Dateinamen
der DB-Backups). `/etc/oxicloud` bekommt jetzt `chmod 750`.

### 12. Robuste Diskspace-Ermittlung

`ACTUAL_DISK_GB` wurde per `df --output=avail ... | tail -1 | tr -dc '0-9'`
ermittelt. Bei einem exotischen oder (temporär) nicht existierenden
`OXICLOUD_HOME`-Elternverzeichnis konnte das eine leere Zeichenkette statt
einer Zahl liefern — der spätere Integer-Vergleich (`-lt`) wäre dann mit
„integer expression expected" abgestürzt, statt die vorgesehene
Fehlerbehandlung zu durchlaufen. `: "${ACTUAL_DISK_GB:=0}"` erzwingt jetzt
einen sauberen Fallback auf `0`.

### 13. Neuer `DRY_RUN`-Modus

Neue Konfigurationsvariable `DRY_RUN` (Standard `false`). Bei `true`
werden alle destruktiven/ändernden Schritte — `chown`, `git reset --hard`,
Paketinstallationen, Node/Rust-Updates, DB-Rolle/Passwort, `.env`-Schreiben,
Build, systemd-Aktionen, Swapfile/Firewall-Änderungen — nur mit `[DRY_RUN]`
geloggt statt ausgeführt. Nützlich, um eine geänderte Konfiguration
(`ENV_OVERRIDE_*`, Pins, `ENABLE_PLUGINS`, ...) vorab durchzuspielen und
den geplanten Ablauf zu sehen, ohne den laufenden Dienst oder das System
tatsächlich zu beeinflussen. Health-Check und Rollback-Logik werden bei
`DRY_RUN=true` komplett übersprungen, da es nichts Reales gibt, das
geprüft werden könnte.

---

## Neuerung in 1.17

### Selbstheilung bei fehlschlagendem `cargo build --release --locked`

Da dieses Script standardmäßig ungepinnt dem `main`-Branch von OxiCloud
folgt, kann es passieren, dass Upstream im main-Branch eine Abhängigkeit
in `Cargo.toml` ändert oder hinzufügt, ohne die eingecheckte `Cargo.lock`
mit zu aktualisieren. `cargo build --release --locked` verweigert dann
bewusst jede Aktualisierung der Lockfile und bricht stattdessen ab:

```
error: cannot update the lock file ... because --locked was passed
```

Vorher musste das jedes Mal von Hand behoben werden
(`cargo generate-lockfile` + Build erneut anstoßen). Das Script macht das
jetzt selbst:

1. Erster Build-Versuch bleibt bewusst strikt mit `--locked` — ein
   „echter" Kompilierfehler (z. B. kaputter Code, fehlende Systemlib) soll
   weiterhin sofort auffallen und nicht durch automatisches Neu-Lock'en
   verschleiert werden.
2. Schlägt nur dieser Versuch fehl, wird **nur** die Lockfile neu erzeugt
   (`cargo generate-lockfile`, ohne `--offline` — braucht kurz Netzwerk)
   und der Release-Build danach **genau einmal** erneut mit `--locked`
   versucht.
3. Schlägt auch dieser zweite Versuch fehl, liegt es an etwas anderem als
   der Lockfile — das Script bricht dann regulär ab (`set -e`), inklusive
   der üblichen Fehler-Benachrichtigung per Webhook, falls konfiguriert.

Kein Verhaltensunterschied, wenn der erste `--locked`-Versuch ohnehin
erfolgreich ist (der Normalfall) — die Zwei-Versuche-Logik greift nur im
Fehlerfall.

---

## Neuerung in 1.16

### Selbstprüfung auf neuere Script-Version (GitHub)

Bei jedem Lauf (nachdem `curl` durch den Preflight-Check garantiert
vorhanden ist) prüft das Script, ob im `main`-Branch von
[roswitina/oxicloud-install](https://github.com/roswitina/oxicloud-install)
eine andere `SCRIPT_VERSION` steht als lokal gerade läuft:

```
Hinweis: Auf GitHub liegt eine andere Version von install-oxicloud.sh
         (lokal: 1.16, dort auf 'main': 1.17).
         https://github.com/roswitina/oxicloud-install
```

Wichtig, was das **nicht** tut:
- **Kein automatisches Update.** Es wird nichts heruntergeladen, ersetzt
  oder ausgeführt — nur die Versionsnummer im Header des Remote-Scripts
  wird per `curl` (seit 1.18 optional mit `GITHUB_TOKEN`, siehe „Neuerungen
  in 1.18", Punkt 3) abgerufen und verglichen.
- **Kein Abbruch bei Fehlschlag.** Kein Internet, GitHub nicht erreichbar,
  Rate-Limit, kein `curl` vorhanden — in jedem Fall wird der Check still
  übersprungen (`|| true`, 5s Timeout), der eigentliche Install-/Update-Lauf
  läuft unbeeinflusst weiter.
- **Kein Spam bei häufigen/automatisierten Läufen.** Der tatsächliche
  GitHub-Abruf erfolgt höchstens alle `UPDATE_CHECK_INTERVAL_HOURS`
  (Standard 24) - der Zeitpunkt des letzten Checks wird in
  `/etc/oxicloud/.update-check-install-oxicloud` gecacht (seit 1.19
  zusätzlich mit der zuletzt gefundenen Remote-Version in Zeile 2, siehe
  „Neuerung in 1.19").

Seit 1.19 erscheint der Hinweis zusätzlich am Ende im Zusammenfassungsblock
erneut (siehe „Neuerung in 1.19") — die grundsätzliche Logik hier (Cache,
Fehlertoleranz, kein Auto-Update) bleibt davon unverändert.

Per `CHECK_FOR_UPDATES=false` komplett abschaltbar (z. B. auf Servern ohne
Internetzugang zu GitHub); `UPDATE_CHECK_REPO`/`UPDATE_CHECK_BRANCH` sind
konfigurierbar, falls ihr das Tooling forkt.

---

## Neuerungen in 1.15

Vier Verbesserungen nach einem weiteren Review — alle betreffen Fälle, in
denen das Script vorher entweder unnötig viel Arbeit machte oder sich in
Randfällen falsch verhalten hätte.

### 1. Health-Check wird bei fester, nicht-lokaler `ENV_OVERRIDE_SERVER_HOST` übersprungen

Der Health-Check prüft fest gegen `http://127.0.0.1:${OXICLOUD_PORT}${HEALTH_CHECK_PATH}`
(Pfad seit 1.18 konfigurierbar, siehe oben). Für `0.0.0.0`/`::` (Dienst
lauscht auf allen Interfaces, `127.0.0.1` also eingeschlossen) ist das
kein Problem. Wird `ENV_OVERRIDE_SERVER_HOST` aber auf eine **feste,
andere** Adresse gesetzt (z. B. `"192.168.1.50"`), lauscht der Dienst dort
und nicht mehr auf `127.0.0.1` — der Check wäre dann bei **jedem** Rebuild
fälschlich fehlgeschlagen und hätte ein unnötiges Rollback ausgelöst,
obwohl der Dienst einwandfrei läuft. Das Script überspringt den Check
jetzt in diesem Fall bewusst, mit dem Hinweis, den Dienst manuell zu
prüfen (`systemctl status oxicloud`).

### 2. Health-Check läuft jetzt auch bei der Erstinstallation

Vorher lief der komplette Health-Check-Abschnitt nur ab dem **zweiten**
Lauf, weil nur dann ein Rollback-Ziel existiert. Damit wurde eine kaputte
**Erstinstallation** (z. B. fehlerhafte `.env`) nie geprüft — das Script
meldete am Ende trotzdem unkommentiert "erfolgreich installiert". Jetzt
läuft der Check immer; nur der eigentliche Rollback-Schritt bleibt
naturgemäß auf den Fall beschränkt, dass es ein `current-good`-Release
gibt (seit 1.18, siehe oben — vorher „ein vorheriges Release"). Schlägt
der Check bei der Erstinstallation fehl, bricht das Script mit einer
klaren Fehlermeldung ab, statt fälschlich Erfolg zu melden.

### 3. Rollback-Status fließt in die Webhook-Meldung ein

Die interne Variable, die bisher nur "es gab ein Rollback" markierte, ohne
je gelesen zu werden, wurde entfernt. Stattdessen trägt ein aussagekräftiger
Text (z. B. "Automatisches Rollback auf .../oxicloud-<hash> (current-good)
erfolgreich.") jetzt direkt in die `NOTIFY_WEBHOOK_URL`-Meldung ein — bei
einem unbeaufsichtigten Cron-Lauf seht ihr damit sofort im Chat/Webhook,
*warum* der Lauf fehlgeschlagen ist, statt nur eines generischen
Exit-Codes.

### 4. `chown -R` läuft nur noch, wenn tatsächlich nötig

Der rekursive `chown` auf `${OXICLOUD_HOME}` (Selbstheilung, siehe
Grundidee) lief bisher bei **jedem** Lauf bedingungslos — bei einem
gewachsenen Checkout mit `releases/` (mehrere Binaries), `target/`
(Rust-Build-Cache) und `node_modules/` unnötig langsam, wenn ohnehin
schon alles korrekt gehört. Ein schneller Scan prüft jetzt vorab, ob
überhaupt eine falsch gehörende Datei existiert; der eigentliche
`chown -R` läuft nur noch in diesem Fall.

---

## Neuerung in 1.14

### Aufbewahrungsgrenze für generische Datei-Backups

`backup_file()` — genutzt für `/etc/oxicloud/.env`, `/etc/systemd/system/oxicloud.service`
und `/etc/fstab` (beim Swapfile-Handling) — legte bei jedem Aufruf eine
weitere Zeitstempel-Kopie unter `<verzeichnis>/backups/` an, bereinigte
aber nie etwas. Im Unterschied zu `DB_BACKUP_KEEP` (Abschnitt 1.13) und
`KEEP_RELEASES` wuchs dieses Verzeichnis damit unbegrenzt — besonders
relevant bei `.env`, die pro Lauf potenziell **zweimal** gesichert wird
(einmal beim Ergänzen neuer Variablen aus der Vorlage, einmal direkt
danach vor dem Setzen von `DATABASE_URL` etc.).

Jetzt bereinigt `backup_file()` nach jedem Aufruf automatisch auf die
neuesten `GENERIC_BACKUP_KEEP` Stände **pro Datei** (Standard `10`).
Zusätzlich gibt es jetzt einen Kollisionsschutz: Fallen zwei Backups
derselben Datei in dieselbe Sekunde (Zeitstempel hat nur
Sekundenauflösung — genau der Fall bei den zwei `.env`-Backups pro Lauf),
wird die PID an den Dateinamen angehängt (`.env.<timestamp>-<pid>.bak`),
statt dass der zweite Aufruf den ersten Backup-Stand stillschweigend
überschreibt.

### Alle Schwellwerte jetzt zentral im Konfigurationsblock

Zusätzlich wurden `DISK_ABORT_THRESHOLD_GB`, `DB_BACKUP_KEEP` und
`HEALTH_RETRIES` (alle drei aus 1.13) sowie das neue `GENERIC_BACKUP_KEEP`
aus ihren bisherigen Positionen direkt über der jeweiligen Codestelle in
den zentralen Konfigurationsblock am Scriptanfang verschoben — seit 1.18
gilt das ebenso für alle neuen Variablen (`GITHUB_TOKEN`, `DRY_RUN`,
`HEALTH_CHECK_PATH`, `HEALTH_CHECK_EXPECTED_CODES`), seit 1.20 auch für
`AUTO_REPAIR_MODIFIED_MIGRATIONS`.

---

## Neuerungen in 1.13

Sieben Verbesserungen nach einem Review des bisherigen Stands — alle
zielen darauf ab, Fehler früher abzufangen bzw. automatisch zu behandeln,
statt sie erst später kryptisch auffallen zu lassen.

### 1. Automatisches Health-Check-Rollback

Bisher war Rollback ein rein manueller Schritt — obwohl das Script mit
den nach Git-Commit-Hash versionierten Binaries unter `releases/` und dem
`current`-Symlink die Infrastruktur dafür längst hatte.

Jetzt gilt: Nach einem Rebuild + Neustart prüft das Script bis zu
`HEALTH_RETRIES`-mal im Abstand von 2 Sekunden, ob der Dienst aktiv ist
**und** auf `http://127.0.0.1:${OXICLOUD_PORT}${HEALTH_CHECK_PATH}` mit
einem der `HEALTH_CHECK_EXPECTED_CODES` antwortet (Pfad/Codes
konfigurierbar seit 1.18, siehe „Neuerungen in 1.18", Punkt 7). Schlägt
das fehl:

```
FEHLER: Dienst antwortet nach 10 Versuchen (je 2s) nicht auf Port 8086/.
    Prüfe: journalctl -u oxicloud -n 50 --no-pager
    Rolle automatisch zurück auf zuletzt gesundes Release: /opt/oxicloud/releases/oxicloud-<alter-hash>
    Rollback erfolgreich, Dienst läuft wieder mit /opt/oxicloud/releases/oxicloud-<alter-hash>.
```

`current` wird automatisch auf das Release hinter `current-good`
zurückgesetzt (seit 1.18, siehe „Neuerungen in 1.18", Punkt 6 — vorher:
„das zuletzt modifizierte andere Release"), der Dienst erneut gestartet,
und das Script beendet sich danach trotzdem mit Exit-Code 1 (damit ein
automatisierter/Cron-Lauf den Fehlschlag als solchen erkennt — siehe
Punkt 7). Gibt es kein `current-good`-Release (z. B. Erstinstallation)
oder scheitert auch der Rollback-Neustart, wird das deutlich ausgegeben —
dann ist manueller Eingriff nötig.

### 2. Automatisches DB-Backup vor jeder Migration

`cargo sqlx migrate run` lief bisher bei jedem Lauf ohne vorheriges
Backup. Jetzt läuft direkt davor:

```bash
sudo -u postgres pg_dump "${DB_NAME}" | gzip > /etc/oxicloud/db-backups/oxicloud-<timestamp>.sql.gz
```

mit `chmod 600` und automatischer Bereinigung auf die letzten
`DB_BACKUP_KEEP` Stände (Standard 10). Schlägt das Backup selbst fehl,
bricht das Script **vor** der Migration ab, statt eine potenziell
riskante Migration ohne Sicherheitsnetz laufen zu lassen. Seit 1.20 dient
dieses Backup zusätzlich als Absicherung für den optionalen
`AUTO_REPAIR_MODIFIED_MIGRATIONS`-Mechanismus (siehe „Neuerung in 1.20").

### 3. Log-Rotation für das Install-Log

`/var/log/oxicloud-install.log` wuchs bisher unbegrenzt (`tee -a` bei
jedem Lauf). Sofern `logrotate` auf dem System vorhanden ist, legt das
Script jetzt bei jedem Lauf idempotent `/etc/logrotate.d/oxicloud-install`
an (wöchentliche Rotation, 8 Generationen, komprimiert,
`copytruncate` — wichtig, da das Log während des Laufs offen gehalten
wird).

### 4. `git fetch` + `reset --hard origin/main` statt `git pull`

Passend zur bereits bestehenden Philosophie, dass `/opt/oxicloud`
ausschließlich vom Script verwaltet wird: `git pull origin main` konnte
an einem divergierten main scheitern, z. B. nach einem Force-Push
upstream im Repository. `git fetch origin main` + `git reset --hard
origin/main` erzwingt stattdessen immer exakt den Stand von
`origin/main`, unabhängig von der lokalen Historie. Betrifft nur den
Fall, dass kein `OXICLOUD_VERSION_PIN` gesetzt ist (also dem
`main`-Branch gefolgt wird) — bei einem festen Tag/Release lief es schon
vorher über `git checkout`. Genau dieses ungepinnte main-Tracking ist
auch die Voraussetzung dafür, dass der in 1.20 behandelte Fall
(nachträglich geänderte, bereits angewendete Migration) überhaupt
auftreten kann.

### 5. Harter Abbruch bei kritisch wenig Diskspace

Bisher gab es nur eine Warnung, falls weniger als die empfohlenen ~20 GB
frei waren; der Build lief trotzdem an und scheiterte im ungünstigsten
Fall erst mitten in `cargo build --release`. Jetzt bricht das Script
**vor** dem Build hart ab, wenn weniger als `DISK_ABORT_THRESHOLD_GB=5`
GB frei sind, mit Hinweisen, wo sich am ehesten Platz freiräumen lässt
(alte Releases, alte DB-Backups, `apt-get clean`). Die zugrunde liegende
Ermittlung der freien GB ist seit 1.18 zusätzlich gegen eine leere
Rückgabe abgesichert (siehe „Neuerungen in 1.18", Punkt 12).

### 6. Firewall-Hinweis bei `0.0.0.0`/`::`

Wird `ENV_OVERRIDE_SERVER_HOST` auf `0.0.0.0` oder `::` gesetzt (Dienst
lauscht auf allen Interfaces), prüft das Script — falls `ufw` vorhanden
ist — ob der Port dort freigegeben ist, und gibt andernfalls einen
deutlichen Hinweis aus, das selbst zu prüfen (Portweiterleitung,
Cloud-Security-Group, `ufw allow ${OXICLOUD_PORT}/tcp` falls gewünscht).
Seit 1.18 wird dabei zuerst geprüft, ob ufw überhaupt **aktiv** ist,
bevor vor einem angeblich nicht freigegebenen Port gewarnt wird (siehe
„Neuerungen in 1.18", Punkt 8) — vorher kam die Warnung fälschlich auch
bei inaktivem ufw. Ist `ufw` nicht vorhanden, erfolgt weiterhin ein
allgemeinerer Hinweis, das über `nftables`/`iptables`/Cloud-Firewall
manuell zu prüfen.

### 7. Optionale Fehler-Benachrichtigung per Webhook

Konfigurationsvariable `NOTIFY_WEBHOOK_URL` (leer = deaktiviert,
Standard). Ein `trap` auf `EXIT` (seit 1.18 `cleanup_on_exit`, siehe
„Neuerungen in 1.18", Punkt 5 — übernimmt zusätzlich das
Swapfile-Aufräumen) sorgt dafür, dass bei **jedem** Fehlschlag des
Scripts (Exit-Code ≠ 0, unabhängig an welcher Stelle) eine kurze
POST-Anfrage mit `{"text": "..."}` an die konfigurierte URL geschickt
wird (kompatibel zu Slack-/Mattermost-Incoming-Webhooks). Relevant vor
allem, falls das Script unbeaufsichtigt per Cron läuft — ohne das fällt
ein fehlgeschlagener Auto-Update-Lauf sonst erst auf, wenn der Dienst
schon länger down ist. Die Benachrichtigung selbst ist bewusst
fehlertolerant (`|| true`, 10s Timeout) und verändert nie den eigentlichen
Exit-Code des Scripts.

---

## Fix in 1.12

Entstanden aus einem echten fehlgeschlagenen Testlauf: Installation in
einem **LXC-Container** (Proxmox, Debian Trixie) brach mitten in der
PostgreSQL-Rolle-Anlage ab, während dieselbe Script-Version auf einer
vollwertigen VM (DietPi, x86) anstandslos durchlief.

### `sudo` fehlte in der Preflight-Paketliste

Ursache im Install-Log:
```
==> Lege PostgreSQL-Rolle und Datenbank an (falls noch nicht vorhanden)...
./install-oxicloud.sh: line 306: sudo: command not found
```

Viele minimale LXC-Templates (insbesondere die offiziellen
Proxmox-Debian-Templates) bringen `sudo` **nicht** vorinstalliert mit — im
Gegensatz zu vollwertigen VMs oder Images wie DietPi, wo es praktisch immer
vorhanden ist. Root zu sein (der `EUID`-Check am Scriptanfang) garantiert
nicht, dass der Befehl `sudo` selbst existiert. Das Script verlässt sich
aber an sehr vielen Stellen auf `sudo -u ...` — DB-Rolle anlegen,
Repo klonen, Rust/Cargo-Aufrufe, `npm run build`, uvm. — daher scheiterte
der Lauf beim allerersten `sudo`-Aufruf.

Vorher:
```bash
REQUIRED_APT_PACKAGES=(git curl openssl build-essential pkg-config libssl-dev postgresql postgresql-contrib ca-certificates jq)
```

Jetzt:
```bash
REQUIRED_APT_PACKAGES=(sudo git curl openssl build-essential pkg-config libssl-dev postgresql postgresql-contrib ca-certificates jq)
```

Der bestehende Preflight-Mechanismus (fehlende Pakete automatisch per
`apt-get install` nachziehen) deckt `sudo` damit von Anfang an mit ab,
noch bevor der erste `sudo -u ...`-Aufruf im Script erreicht wird.

**Falls du bereits einen fehlgeschlagenen Lauf mit einer älteren Version
in einem solchen Container hattest:** einfach `apt-get install -y sudo`
manuell nachholen oder das Script erneut mit Version 1.12 (oder neuer)
ausführen — Idempotenz sorgt dafür, dass der Rest des vorherigen
(Teil-)Laufs sauber fortgesetzt wird.

---

## Fixes in 1.11

Entstanden aus einem Code-Review, nicht aus einem konkreten Vorfall bei
diesem Script — aber alle drei Muster waren real bei anderen Skripten des
Projekts aufgetreten.

### 1. `set -e`-Fallstrick bei der Node.js-LTS-Ermittlung

```bash
LATEST_LTS_MAJOR="$(curl -fsSL https://nodejs.org/dist/index.json | jq -r '...' | sed '...' | cut -d. -f1)"
```

Das war eine plain Command-Substitution mit Pipe unter `set -e -o pipefail`
**ohne** Absicherung. Schlug `curl` fehl (nodejs.org nicht erreichbar,
Netzwerk-Hänger), beendete sich das **ganze Script sofort und
stillschweigend** an dieser Zeile — der direkt darunterstehende Fallback
(`LATEST_LTS_MAJOR=24`) wurde **nie erreicht**. Jetzt mit `|| true`
abgesichert:

```bash
LATEST_LTS_MAJOR="$(curl -fsSL https://nodejs.org/dist/index.json 2>/dev/null | jq -r '...' 2>/dev/null | sed '...' | cut -d. -f1)" || true
```

`LATEST_LTS_MAJOR` bleibt bei einem Fehlschlag einfach leer, der
nachfolgende `if [[ -z "${LATEST_LTS_MAJOR}" ]]`-Fallback greift dann wie
ursprünglich vorgesehen. Derselbe Fallstrick wurde in 1.18 an der
analogen Stelle für die `OXICLOUD_VERSION_PIN=latest`-Ermittlung gefunden
und behoben (siehe „Neuerungen in 1.18", Punkt 1).

### 2. DB-Passwort wurde nur beim Erstanlegen der Rolle gesetzt

Vorher:
```bash
sudo -u postgres psql -tc "SELECT 1 FROM pg_roles WHERE rolname='${DB_USER}'" | grep -q 1 || \
  sudo -u postgres psql -c "CREATE ROLE ${DB_USER} WITH LOGIN PASSWORD '${DB_PASS}';"
```
Existierte die Rolle bereits — z. B. nach einem abgebrochenen vorherigen
Lauf oder einer aus einem Backup wiederhergestellten Datenbank — mit einem
**anderen** Passwort als in `/etc/oxicloud/.db_password` gespeichert, blieb
das unbemerkt, bis `sqlx migrate run` oder der Dienst selbst mit einem
kryptischen Auth-Fehler scheiterte.

Jetzt läuft bei **jedem** Lauf zusätzlich:
```bash
sudo -u postgres psql -c "ALTER ROLE ${DB_USER} WITH PASSWORD '${DB_PASS}';"
```
(idempotent, harmlos falls das Passwort ohnehin schon übereinstimmt), plus
direkt danach ein echter Verbindungstest:
```bash
PGPASSWORD="${DB_PASS}" psql -h localhost -U "${DB_USER}" -d "${DB_NAME}" -c "SELECT 1;"
```
Schlägt der Test fehl, bricht das Script mit einer konkreten Fehlermeldung
ab (inkl. Hinweis auf `pg_hba.conf`), statt erst später kryptisch zu
scheitern.

### 3. DB-Passwort stand im Klartext im systemd-Unit-File

Vorher enthielt die generierte `oxicloud.service` diese Zeile:
```ini
Environment=DATABASE_URL=postgres://oxicloud:<klartext-passwort>@localhost:5432/oxicloud
```
Unit-Files unter `/etc/systemd/system/` sind standardmäßig `644` — **für
alle lokalen User lesbar**. Das stand damit im Widerspruch zur sonst
vorbildlich restriktiven Rechtevergabe des Scripts (`.env` mit `640`,
`.db_password` mit `600`).

Jetzt wird `DATABASE_URL` stattdessen zusätzlich in die (weiterhin `640`,
`root:oxicloud`) `.env` geschrieben:
```bash
set_env_var "DATABASE_URL" "${DATABASE_URL}" "${CONFIG_DIR}/.env"
```
und die Unit lädt sie ausschließlich über `EnvironmentFile=/etc/oxicloud/.env`
— die `Environment=DATABASE_URL=...`-Zeile im Unit-File ist komplett
entfernt.

**Falls du eine ältere Installation (vor 1.11) hast**: Nach dem Update mit
diesem Script einmal prüfen, ob das alte Unit-File noch die Klartext-Zeile
enthält, und ggf. manuell bereinigen:
```bash
grep -n "DATABASE_URL" /etc/systemd/system/oxicloud.service
```
Ein erneuter Lauf von `install-oxicloud.sh` schreibt die Unit ohnehin neu
(mit vorherigem Backup unter `/etc/systemd/system/backups/`).

---

## Voraussetzungen

- Debian/Ubuntu mit systemd
- root-Zugriff (seit 1.28 wird `sudo` nicht mehr benötigt — das Script nutzt `runuser`)
- Internetzugang auf dem Zielserver (für `apt`, GitHub, crates.io, npm-Registry, rustup, NodeSource, optional den Webhook-Endpunkt aus `NOTIFY_WEBHOOK_URL`)
- Ausreichend Ressourcen zum Kompilieren — siehe „Ressourcenbedarf“ unten. Fehlt genug RAM **und** steht ein Build an, legt das Script selbst einen vorübergehenden Swap an.
- `logrotate` (optional): falls vorhanden, wird eine Rotation für `/var/log/oxicloud-install.log` eingerichtet
- `nftables` wird bei Bedarf automatisch installiert (nur für den Port-Schutz aus `REVERSE_PROXY_IPS`)

Wird **auf dem Zielserver selbst** installiert:
- Rust (via `rustup`, im Home des Dienstbenutzers)
- Node.js (via NodeSource, systemweit; nur zum Bauen des Frontends)
- PostgreSQL (via `apt`)
- `sqlx-cli` (für Datenbank-Migrationen)

---

## Aufruf

```bash
sudo bash install-oxicloud.sh                 # normaler Lauf (Installation oder Update)
sudo bash install-oxicloud.sh --dry-run       # nur anzeigen, nichts ändern
sudo bash install-oxicloud.sh --import-config /pfad/zum/alten/install-oxicloud.sh
                                              # Einstellungen eines älteren Scripts
                                              # nach /etc/oxicloud/install.conf übernehmen
sudo bash install-oxicloud.sh --help
```

**Script aktualisieren:** einfach die Datei durch die neue Version ersetzen.
Die Einstellungen liegen seit 1.28 in `/etc/oxicloud/install.conf` und
bleiben erhalten; neue Einstellungen ergänzt das Script dort automatisch mit
Standardwert und Erklärung.

---

## Einstellungen: `/etc/oxicloud/install.conf`

Beim ersten Lauf wird `install.conf` aus dem Konfigurationsblock am Anfang
des Scripts erzeugt (root, 600). **Danach dort ändern** — Änderungen im
Script selbst wirken nur noch für Einstellungen, die in `install.conf`
fehlen.

| Variable | Standard | Bedeutung |
|---|---|---|
| `OXICLOUD_USER` | `oxicloud` | Systembenutzer, unter dem geklont, gebaut und betrieben wird |
| `OXICLOUD_HOME` | `/opt/oxicloud` | Git-Arbeitskopie, Releases und Toolchain — wird ausschließlich vom Script verwaltet |
| `OXICLOUD_PORT` | `8086` | Port von OxiCloud; wird seit 1.29 als `OXICLOUD_SERVER_PORT` in die `.env` geschrieben |
| `DB_NAME` / `DB_USER` | `oxicloud` | Name von Datenbank und Postgres-Rolle |
| `REPO_URL` | `https://github.com/AtalayaLabs/OxiCloud.git` | Woher geklont wird |
| `STORAGE_DIR` | `/mnt/oxicloud-data/storage` | Ablage der Nutzerdaten (`OXICLOUD_STORAGE_PATH`), am besten eigene Platte/Partition |
| `DRY_RUN` | `false` | `true` = keine echten Änderungen, nur Logging (alternativ `--dry-run`) |
| `KEEP_RELEASES` | `5` | Wie viele Release-Verzeichnisse behalten werden; `current` und `current-good` bleiben immer. `0` = nie aufräumen |
| `NODE_VERSION_PIN` / `RUST_VERSION_PIN` | leer | Leer = jeweils neueste Version; sonst z. B. `"22"` bzw. `"1.82.0"` |
| `REBUILD_ON_TOOLCHAIN_UPDATE` | `false` | `true` = jedes neue Rust-Release löst einen Neubau aus (Verhalten bis 1.27) |
| `ENV_LANGUAGE` | `de` | Sprache der Erklärungstexte in der `.env`: `""` = nicht verwalten, `"de"`, `"en"`. Lässt sich auch im Web-Editor umstellen |
| `ENV_TEMPLATE_DIR` | `/etc/oxicloud` | Ordner mit übersetzten Vorlagen `example.env.<sprache>` |
| `ENV_OVERRIDE_SERVER_HOST` | leer | Überschreibt `OXICLOUD_SERVER_HOST`: `"0.0.0.0"` = alle Schnittstellen (Proxy auf anderem Rechner), `"127.0.0.1"` = nur lokal |
| `ENV_OVERRIDE_BASE_URL` | leer | Öffentliche Adresse, z. B. `"https://cloud.example.com"` — hinter einem Proxy **Pflicht** |
| `REVERSE_PROXY_IPS` | leer | IP(s)/Netze des Reverse Proxys — setzt `OXICLOUD_TRUST_PROXY_CIDR` und beschränkt den Port (siehe 1.29) |
| `RESTRICT_PORT_TO_PROXY` | `true` | Port per nftables nur für den Proxy (und lokal) öffnen |
| `OXICLOUD_VERSION_PIN` | leer | Leer = `main`-Branch; `"latest"` = neuestes GitHub-Release; `"vX.Y.Z"` = fester Tag. **Empfehlung:** für produktive Instanzen fest pinnen |
| `ENABLE_PLUGINS` | `false` | `true` baut mit Cargo-Feature `plugins` und setzt `OXICLOUD_ENABLE_PLUGINS=true` |
| `NOTIFY_WEBHOOK_URL` | leer | Webhook (Slack/Mattermost-kompatibel), der bei einem fehlgeschlagenen Lauf aufgerufen wird |
| `GENERIC_BACKUP_KEEP` | `10` | Zeitstempel-Backups **pro Datei** (`.env`, systemd-Unit, `install.conf`); `0` = keine Bereinigung |
| `BACKUP_DIR` | `/var/backups/oxicloud` | Ablage für DB-Backups (`db/`) und Sicherungen vor dem Klonen (`pre-clone/`), nur root |
| `DB_BACKUP_KEEP` | `10` | Wie viele DB-Backups (vor jeder Migration) behalten werden |
| `AUTO_REPAIR_MODIFIED_MIGRATIONS` | `false` | Geänderte, bereits angewendete Migration automatisch neu anwenden (siehe 1.20) |
| `AUTO_RESTORE_DB_ON_ROLLBACK` | `false` | Nach fehlgeschlagenem Start mit Migration: DB-Backup einspielen und zurückrollen (siehe 1.28) |
| `DISK_ABORT_THRESHOLD_GB` | `5` | Unter diesem freien Platz wird vor einem Build abgebrochen |
| `SWAP_SIZE_GB` | `8` | Größe des vorübergehenden Build-Swaps bei wenig RAM |
| `HEALTH_RETRIES` | `10` | Versuche (je 2 s) für den Health-Check nach einem Neustart |
| `HEALTH_CHECK_PATH` | `"/"` | Geprüfter Pfad |
| `HEALTH_CHECK_EXPECTED_CODES` | `"200 301 302 401"` | Akzeptierte HTTP-Codes |
| `CHECK_FOR_UPDATES` | `true` | Prüft (gecacht) auf eine neuere Script-Version auf GitHub — rein informativ |
| `UPDATE_CHECK_REPO` / `UPDATE_CHECK_BRANCH` | `roswitina/oxicloud-install` / `main` | Quelle für den Versionsvergleich |
| `UPDATE_CHECK_INTERVAL_HOURS` | `24` | Mindestabstand zwischen zwei GitHub-Abrufen |
| `GITHUB_TOKEN` | leer | Optional, hebt das anonyme GitHub-Rate-Limit an |
| `SERVICE_HARDENING` | `true` | Zusätzliche systemd-Härtung der OxiCloud-Unit; bei Problemen (z. B. unprivilegierter LXC) `false` |
| `SERVICE_EXTRA_RW_PATHS` | leer | Weitere Pfade, in die der Dienst schreiben darf (z. B. `OXICLOUD_TEMP_DIR`) |
| `PROGRESS` | `auto` | Fortschrittszeile im Terminal: `auto`, `on`, `off` |

Alle `ENV_OVERRIDE_*`-Variablen greifen nur, wenn sie nicht leer sind.

**Vom Script bei jedem Lauf gesetzte `.env`-Werte:** `OXICLOUD_DB_CONNECTION_STRING`,
`DATABASE_URL`, `OXICLOUD_STORAGE_PATH`, `OXICLOUD_STATIC_PATH`,
`OXICLOUD_SERVER_PORT` sowie — falls die passende Einstellung gesetzt ist —
`OXICLOUD_SERVER_HOST`, `OXICLOUD_BASE_URL`, `OXICLOUD_TRUST_PROXY_CIDR` und
`OXICLOUD_ENABLE_PLUGINS`. Diese Werte dauerhaft nur über `install.conf`
ändern; der Web-Editor zeigt sie deshalb gesperrt an.

---

## Ablauf im Detail

Der Lauf ist in acht Schritte gegliedert, die mit `[n/8]` und Dauer angezeigt
werden:

1. **Vorbereitung:** Basis-Pakete prüfen und fehlende installieren (virtuelle
   Pakete wie `postgresql-contrib` gelten als vorhanden), Backup-Ordner
   anlegen, Hinweis auf eine neuere Script-Version.
2. **Quellcode:** Systembenutzer anlegen, Klonen bzw. `git fetch` +
   `reset --hard` (oder Checkout des gepinnten Tags). Lokale Änderungen an
   getrackten Dateien werden vorher als Patch gesichert. Entscheidung, ob
   gebaut werden muss (Commit, Features, gepinnte Rust-Version).
3. **Werkzeuge:** Rust (rustup) und `sqlx-cli`; Node.js nur, wenn gebaut wird.
4. **Datenbank:** PostgreSQL-Rolle/-Datenbank anlegen, stabiles Passwort
   durchsetzen (per stdin, nicht in der Prozessliste), Verbindung prüfen.
5. **Konfiguration:** `.env` anlegen bzw. mit der Vorlage abgleichen (Sprache
   siehe `ENV_LANGUAGE`), verwaltete Werte setzen (Backup nur bei echter
   Änderung), Erreichbarkeit prüfen, ggf. Port-Schutz einrichten, Rechte und
   ACLs setzen, neue Einstellungen in `install.conf` ergänzen.
6. **Build** (nur bei Änderungen): Frontend und Release-Binary bauen, als
   eigenes Release-Verzeichnis ablegen. **Der laufende Dienst bleibt dabei
   unberührt.**
7. **Bereitstellung:** Dienst stoppen, DB-Backup + Migration (nur falls
   nötig), `current` umschalten, systemd-Unit schreiben, Dienst starten.
8. **Prüfung:** Health-Check auf der Adresse, auf der OxiCloud lauscht; bei
   Fehler automatisches Rollback auf `current-good` (nach einer Migration
   abhängig von `AUTO_RESTORE_DB_ON_ROLLBACK`); alte Releases aufräumen.

Am Ende folgt die Zusammenfassung mit URL, aktivem und zuletzt gesundem
Release, Stand der `.env`, Reverse-Proxy- und Port-Schutz-Status, Adresse
des Web-Editors (falls installiert), Zeitübersicht und allen Hinweisen
(Netzwerk, Übersetzung, neue Script-Version).

---

## Was garantiert erhalten bleibt (idempotent über mehrere Läufe)

| Was | Mechanismus |
|---|---|
| Einstellungen | `/etc/oxicloud/install.conf`; neue Einstellungen werden nur ergänzt |
| DB-Passwort | `/etc/oxicloud/.db_password` (600), wiederverwendet und bei jedem Lauf per `ALTER ROLE` durchgesetzt |
| Eigene `.env`-Werte | Nur fehlende Variablen werden ergänzt; Sprachumbau nur mit Prüfung, dass kein wirksamer Wert sich ändert |
| `.env`, systemd-Unit, `install.conf` | Zeitstempel-Backup in `backups/` neben der Datei — nur bei echter Änderung, begrenzt auf `GENERIC_BACKUP_KEEP` |
| Datenbank | `pg_dump` vor jeder Migration nach `/var/backups/oxicloud/db/`, begrenzt auf `DB_BACKUP_KEEP` |
| Lokale Änderungen in `OXICLOUD_HOME` | Als Patch unter `local-changes-backup/` gesichert, dann verworfen |
| Nicht-leeres, noch nicht geklontes `OXICLOUD_HOME` | Tarball unter `/var/backups/oxicloud/pre-clone/`; schlägt er fehl, wird nichts gelöscht |
| Releases | `KEEP_RELEASES`; `current` und `current-good` werden nie gelöscht |
| Zuletzt gesundes Release | Symlink `current-good`, nur nach erfolgreichem Health-Check gesetzt |

---

## Sicherheit: Datei-Rechte im Überblick

| Datei/Verzeichnis | Rechte | Enthält |
|---|---|---|
| `/etc/oxicloud/` | `750`, root | Konfigurationsverzeichnis |
| `/etc/oxicloud/install.conf` | `600`, root | Einstellungen des Scripts (u. a. `GITHUB_TOKEN`, Webhook-URL); wird nur geladen, wenn root gehört und für niemanden sonst beschreibbar |
| `/etc/oxicloud/.env` | `640`, `root:oxicloud` | Konfiguration von OxiCloud inkl. DB-Verbindung |
| `/etc/oxicloud/.db_password` | `600`, root | DB-Passwort |
| `/etc/oxicloud/port-guard.nft` | `640`, root | nftables-Regeln des Port-Schutzes |
| `/var/backups/oxicloud/` | `700`, root | DB-Backups (`db/*.sql.gz`) und Sicherungen vor dem Klonen |
| `/var/log/oxicloud-install.log` | `600`, root | Install-Log (seit 1.27 ohne DB-Passwort) |
| `/etc/systemd/system/oxicloud.service` | `644` | Unit ohne Passwörter; Dienst darf nur in den Storage schreiben |

Ist **oxicloud-envedit** installiert, erhält dessen Benutzer per POSIX-ACL
Leserecht auf genau `/etc/oxicloud/.env`, `/etc/oxicloud/example.env.de` und
`/opt/oxicloud/example.env` (plus Durchgangsrecht auf die beiden
Verzeichnisse) — nicht auf `install.conf`, `.db_password`, Backups oder
Nutzerdaten.

---

## Versionierte Releases & Rollback

Seit 1.28 ist jedes Release ein Verzeichnis:

```
/opt/oxicloud/releases/<commit>[-plugins]-<zeitstempel>/
    oxicloud            Binary
    static-dist/        Frontend
    resources/themes/   Themes
    migrations/         Migrationen dieses Stands
    COMMIT
```

- **`current`** zeigt auf das aktive Release (Arbeitsverzeichnis des Dienstes).
- **`current-good`** zeigt auf das Release, das zuletzt einen Health-Check
  bestanden hat — das Ziel des automatischen Rollbacks.

**Automatisch:** Antwortet der Dienst nach einem Neustart nicht innerhalb von
`HEALTH_RETRIES` × 2 Sekunden, rollt das Script auf `current-good` zurück.
Wurden in diesem Lauf Migrationen angewendet, startet das alte Release mit
dem neuen Schema nicht; dann entscheidet `AUTO_RESTORE_DB_ON_ROLLBACK`:
`true` = DB umbenennen, Backup einspielen, zurückrollen; `false` = das
Script gibt die genauen Befehle aus. Das Script endet in jedem Fall mit
Exit-Code 1.

**Manuell** auf ein bestimmtes Release wechseln (ohne Migrationen dazwischen):

```bash
sudo ln -sfn /opt/oxicloud/releases/<release-verzeichnis> /opt/oxicloud/current
sudo systemctl restart oxicloud
```

---

## Ressourcenbedarf beim Kompilieren

`cargo build --release` mit LTO ist speicherhungrig. Empfohlen: 4+ CPU-Kerne,
16+ GB RAM, ~20 GB freier Speicher. Am Anfang jedes Laufs steht eine kurze
Zeile mit CPU/RAM/Speicher; der ausführliche Hinweis kommt nur, wenn
tatsächlich gebaut wird.

Bei weniger als 16 GB RAM und ohne aktiven Swap legt das Script für den Build
vorübergehend `SWAP_SIZE_GB` (8) GB Swap an — als eigene Datei
`/opt/oxicloud-build.swap`, ohne `/etc/fstab`-Eintrag — und entfernt sie
nach dem Lauf über den EXIT-Trap wieder, auch bei einem Abbruch. Ist dafür
nicht genug Platz frei oder schlägt `swapon` fehl, wird ohne Swap gebaut.

Unter `DISK_ABORT_THRESHOLD_GB` (5) GB freiem Speicher bricht das Script vor
einem Build ab. Nach dem Build darf man CPU/RAM einer VM wieder
zurückstellen (Betrieb: ca. 2 CPU / 3 GB RAM).

---

## Versions-Pinning

Standardmäßig läuft alles auf dem jeweils neuesten Stand:
- OxiCloud: `main`-Branch (via `git fetch` + `reset --hard origin/main`)
- Node.js: neueste LTS-Major-Version (nur beim Bauen)
- Rust: `rustup update stable` (nur beim Bauen)

Für reproduzierbare Deployments `OXICLOUD_VERSION_PIN`, `NODE_VERSION_PIN`
und `RUST_VERSION_PIN` in `install.conf` setzen. Nur beim ungepinnten
`main`-Branch kann eine bereits angewendete Migration nachträglich geändert
werden (siehe 1.20) — ein fester Release-Tag vermeidet das.

---

## Web-Editor oxicloud-envedit

Für die Bearbeitung der `.env` im Browser gibt es den separaten Web-Editor
**oxicloud-envedit** (eigene Anleitung: `oxicloud-envedit.md`). Das Script
arbeitet mit ihm zusammen:

- gemeinsame Sperrdatei `/var/run/oxicloud-install.lock` — Script und Editor
  schreiben die `.env` nie gleichzeitig;
- gemeinsamer Backup-Ordner `/etc/oxicloud/backups/` mit derselben
  Aufbewahrung;
- der Editor kann `ENV_LANGUAGE` in `install.conf` setzen (Datei bleibt 600,
  Backup vorher), sodass Script und `.env` dieselbe Sprache verwenden;
- das Script erneuert bei jedem Lauf die Leserechte des Editors und zeigt
  seine Adresse in der Zusammenfassung.

---

## Logs

```bash
journalctl -u oxicloud -f                  # Dienst-Logs (laufender Betrieb)
sudo tail -f /var/log/oxicloud-install.log # Install-/Update-Läufe des Scripts
```

Das Install-Log ist nur für root lesbar und wird (sofern `logrotate`
vorhanden ist) wöchentlich rotiert, 8 Generationen, komprimiert.

---

## Troubleshooting

**„ABBRUCH: unerwarteter Fehler in Zeile N“:**
Seit 1.25 meldet das Script unerwartete Abbrüche mit Zeile und Befehl. Diese
Meldung und das Install-Log weitergeben. Hatte das Script den Dienst schon
gestoppt, versucht es ihn vor dem Ende wieder zu starten.

**„install.conf (oder /etc/oxicloud) gehört nicht root oder ist für andere beschreibbar“:**
Aus Sicherheitsgründen wird die Datei dann nicht geladen. Beheben:
```bash
chown root:root /etc/oxicloud /etc/oxicloud/install.conf
chmod 750 /etc/oxicloud; chmod 600 /etc/oxicloud/install.conf
```

**Änderung im Konfigurationsblock des Scripts wirkt nicht:**
Seit 1.28 gelten die Werte aus `/etc/oxicloud/install.conf`. Dort ändern —
oder Werte eines älteren Scripts mit `--import-config` übernehmen.

**Netzwerk-Warnungen am Ende („Port … ist im Netz für JEDEN erreichbar“, „OXICLOUD_BASE_URL ist nicht gesetzt“):**
Siehe „Neuerungen in 1.29“: Hinter einem Reverse Proxy `REVERSE_PROXY_IPS`
und `ENV_OVERRIDE_BASE_URL="https://…"` setzen; läuft der Proxy auf einem
anderen Rechner, zusätzlich `ENV_OVERRIDE_SERVER_HOST="0.0.0.0"`.

**„Port-Schutz konnte nicht geprüft/geladen werden“:**
nftables-Regel ungültig oder `nft` nicht nutzbar (z. B. eingeschränkter
Container). Der Port bleibt dann ungeschützt — selbst per Firewall auf den
Proxy beschränken oder `RESTRICT_PORT_TO_PROXY=false` setzen.

**Dienst startet nach Änderung der Unit nicht (Härtung):**
Das Script stellt die vorherige Unit automatisch wieder her und meldet das.
Ursache meist die Härtung in einem unprivilegierten LXC-Container:
`SERVICE_HARDENING=false` in `install.conf`, oder fehlende Schreibpfade in
`SERVICE_EXTRA_RW_PATHS` eintragen.

**„SICHERHEIT: Ältere Einträge in /var/log/oxicloud-install.log enthalten das DB-Passwort“:**
Betrifft Logs bis Version 1.26. Die im Hinweis genannten Befehle ausführen
(Zeilen entfernen, alte Logs löschen, `.db_password` löschen und das Script
erneut ausführen — es erzeugt dann ein neues Passwort).

**„Umbau der .env auf 'de' abgebrochen – diese Einstellungen wären verändert worden“:**
Die Sicherheitsprüfung hat angeschlagen; die `.env` bleibt unverändert. Die
genannten Variablen ansehen (z. B. doppelt mit unterschiedlichen Werten),
bereinigen und erneut ausführen.

**„ENV_LANGUAGE=de, aber …/example.env.de fehlt“:**
Die deutsche Vorlage nach `/etc/oxicloud/example.env.de` kopieren. Eine
vollständige Übersetzung liegt dem Web-Editor bei; mit ihm lassen sich
Übersetzungen auch pflegen.

**Hinweis „… ist in example.env.de noch nicht übersetzt“:**
Upstream hat neue Variablen hinzugefügt. Entweder die Vorlage nachziehen
oder im Web-Editor „Restliche online übersetzen“ verwenden — die
Übersetzungen landen dann auch in `example.env.de`.

**`error: migration X was previously applied but has been modified`:**
Siehe „Neuerung in 1.20“. Manuell beheben (nach Prüfung der Änderung):
```bash
runuser -u postgres -- psql -d oxicloud -c "DELETE FROM _sqlx_migrations WHERE version = <Version>;"
```
Langfristig `OXICLOUD_VERSION_PIN` auf einen festen Release-Tag setzen.

**Health-Check nach einer Migration fehlgeschlagen, kein automatisches Rollback:**
Mit `AUTO_RESTORE_DB_ON_ROLLBACK=false` (Standard) gibt das Script die
genauen Befehle aus (DB umbenennen, Backup aus `/var/backups/oxicloud/db/`
einspielen, `current` auf `current-good`). Erst `journalctl -u oxicloud -n 100`
prüfen.

**Build bricht mit `signal: 9, SIGKILL` ab:**
Fast immer zu wenig RAM. Mehr RAM bereitstellen, `SWAP_SIZE_GB` erhöhen
oder auf einer stärkeren Maschine bauen (Prebuilt-Tooling).

**„Nur noch ca. X GB frei … Breche vor dem Build ab“:**
Platz freigeben — alte Releases unter `/opt/oxicloud/releases`
(`KEEP_RELEASES`), alte DB-Backups unter `/var/backups/oxicloud/db`
(`DB_BACKUP_KEEP`), `apt-get clean` — und erneut ausführen.

**„Ein anderer Lauf dieses Scripts ist bereits aktiv“:**
`flock` auf `/var/run/oxicloud-install.lock`. Dieselbe Sperre nutzt der
Web-Editor beim Speichern — prüfen, ob gerade ein Lauf oder ein
Speichervorgang aktiv ist (`ps aux | grep -E 'install-oxicloud|oxicloud-envedit'`).

**„Konnte neuestes GitHub-Release nicht ermitteln“ (bei `OXICLOUD_VERSION_PIN=latest`):**
Kein Internet, GitHub nicht erreichbar oder Rate-Limit — ggf. `GITHUB_TOKEN`
setzen.

**„Verbindung zur Datenbank … schlägt fehl“:**
Meist erlaubt `pg_hba.conf` kein Passwort-Login für `localhost`. Prüfen:
```bash
grep -v '^#' /etc/postgresql/*/main/pg_hba.conf
```
Auf `scram-sha-256` (oder `md5`) umstellen, dann `systemctl restart postgresql`.

**Webhook-Benachrichtigung kommt nicht an:**
URL vom Server aus erreichbar? Manuell testen:
```bash
curl -fsS -m 10 -X POST -H "Content-Type: application/json" \
  -d '{"text":"Testnachricht"}' "<NOTIFY_WEBHOOK_URL>"
```

**Möchte einen Lauf vorab testen, ohne das System zu verändern:**
`sudo bash install-oxicloud.sh --dry-run`.

---

Lizenz: **MIT**
