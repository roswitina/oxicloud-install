#!/usr/bin/env bash
#
# Native (non-container) install script for OxiCloud
# https://github.com/AtalayaLabs/OxiCloud
#
# Version:          1.31
# Lizenz:           MIT
# Erstellt am:      2026-07-13 15:59 UTC
# Zuletzt geändert: 2026-12-08 UTC (Review-Fixes, Zusammenspiel mit oxicloud-envedit)
#
# Changelog:
#   1.31 - oxicloud-envedit: Leserecht (ACL) auch auf die englische Vorlage
#          ${OXICLOUD_HOME}/example.env (plus Durchgangsrecht auf ${OXICLOUD_HOME}).
#          OXICLOUD_HOME ist nur für den Dienstbenutzer zugänglich, und git
#          ersetzt die Datei bei jedem Upstream-Update durch eine neue - deshalb
#          wird das Recht bei jedem Lauf nach dem Abgleich neu gesetzt. Nur diese
#          eine Datei wird lesbar, nicht der übrige Quellcode.
#   1.30 - Review-Fixes und Zusammenspiel mit dem Web-Editor oxicloud-envedit:
#          1) SICHERHEIT: Die nft-Fehlerausgabe ging als root nach der festen
#             Datei /tmp/oxicloud-nft.err. Ein lokaler Benutzer hätte dort einen
#             Symlink anlegen können (Schreiben als root in eine fremde Datei,
#             nur durch fs.protected_symlinks abgemildert). Jetzt mktemp.
#          2) BUGFIX .env-Backups: Vor dem Setzen der verwalteten Werte wurde bei
#             JEDEM Lauf ein Backup angelegt, auch ohne Änderung. Nach
#             GENERIC_BACKUP_KEEP (10) ruhigen Läufen war das letzte Backup mit
#             echtem Unterschied wegrotiert - derselbe Fehler, der in 1.28 bei den
#             DB-Backups behoben wurde. Die Werte werden jetzt in einer
#             Arbeitskopie gesetzt; Backup + Schreiben nur, wenn sich etwas ändert.
#          3) set_env_var(): Gibt es eine Variable nur auskommentiert (#KEY=...),
#             wird diese Zeile an ihrer Stelle aktiviert (Erklärungstext bleibt
#             direkt darüber). Bisher kam eine zweite Zeile ans Dateiende, und die
#             auskommentierte Vorlage stand weiter mitten in der Datei.
#          4) Hinweis "Storage liegt auf keiner eigenen Partition" prüft jetzt mit
#             findmnt, ob STORAGE_DIR auf demselben Dateisystem wie / liegt. Bisher
#             war /mnt fest eingebaut und ein anderer STORAGE_DIR wurde falsch
#             beurteilt.
#          5) Zusammenfassung: "URL" zeigt die öffentliche Adresse (OXICLOUD_BASE_URL)
#             bzw. bei nur lokal lauschendem Dienst 127.0.0.1 - bisher immer die
#             erste Netzwerk-IP, auch wenn OxiCloud dort gar nicht erreichbar war.
#          6) Schrittübersicht: kein führendes Komma mehr bei "nur Migration".
#          7) oxicloud-envedit: Ist der Web-Editor installiert, werden seine
#             Leserechte (ACL) auf .env und example.env.de nach jedem Lauf
#             sichergestellt, und die Zusammenfassung zeigt seine Adresse. Der
#             Editor nutzt dieselbe Sperrdatei (/var/run/oxicloud-install.lock) -
#             Installer und Editor schreiben die .env nie gleichzeitig.
#   1.29 - Reverse Proxy (z. B. Nginx Proxy Manager auf einem anderen Rechner):
#          1) Neue Einstellung REVERSE_PROXY_IPS: setzt OXICLOUD_TRUST_PROXY_CIDR
#             (echte Client-IPs für Rate-Limits/Konto-Sperren/Logs) und
#             beschränkt mit RESTRICT_PORT_TO_PROXY=true (Standard) den
#             OxiCloud-Port per eigener nftables-Tabelle auf den Proxy. Die
#             Tabelle betrifft nur diesen Port und wird über die Unit
#             oxicloud-port-guard.service bei jedem Start vor OxiCloud geladen.
#          2) Erreichbarkeit wird anhand der WIRKSAMEN .env-Werte geprüft. Bisher
#             gab es nur bei ENV_OVERRIDE_SERVER_HOST=0.0.0.0 einen Hinweis -
#             der Standard der example.env ist aber 0.0.0.0, d. h. der Port war
#             ohne jede Warnung im ganzen Netz offen. Neue Warnungen: Port offen
#             ohne Proxy-Beschränkung, OXICLOUD_BASE_URL fehlt (Login über die
#             Domain schlägt fehl) oder ist http:// hinter dem Proxy, Proxy auf
#             anderem Rechner bei OxiCloud nur auf 127.0.0.1. Die Warnungen
#             stehen auch in der Zusammenfassung.
#          3) BUGFIX Health-Check: wurde bei jedem ENV_OVERRIDE_SERVER_HOST
#             außer 0.0.0.0/:: übersprungen, auch bei 127.0.0.1. Jetzt wird
#             immer geprüft, und zwar auf der Adresse, auf der OxiCloud lauscht
#             (0.0.0.0 -> 127.0.0.1, :: -> [::1], feste IP -> diese IP).
#          4) OXICLOUD_PORT wird jetzt als OXICLOUD_SERVER_PORT in die .env
#             geschrieben (bisher wirkte eine Änderung nur auf den Health-Check).
#   1.28 - Neuer Ablauf, Konfigurationsdatei, ruhigere Läufe, Fortschritt:
#          1) NEUER ABLAUF: Gebaut wird jetzt, während der alte Dienst
#             unverändert weiterläuft. Erst danach: Dienst stoppen -> DB-Backup
#             (nur bei ausstehenden Migrationen) -> Migration -> auf das neue
#             Release umschalten -> starten -> Health-Check. Bisher lief die
#             Migration VOR dem (oft 20-40 Minuten langen) Build: Die alte
#             Binary arbeitete so lange auf dem neuen Schema, und ein
#             fehlgeschlagener Build hinterließ eine migrierte DB mit alter
#             Binary. Der Build braucht keine Datenbank (OxiCloud nutzt keine
#             sqlx-Makros mit Compile-Zeit-Prüfung); DATABASE_URL ist beim
#             Build nur noch ein Platzhalter ohne Passwort.
#          2) RELEASES SIND VERZEICHNISSE: releases/<commit>[-plugins]-<zeit>/
#             mit Binary, Frontend (static-dist), Themes und Migrationen. Der
#             Dienst läuft aus current/ (WorkingDirectory). Ein Rollback stellt
#             damit Binary UND passendes Frontend wieder her. Bisher wurde das
#             Frontend direkt im Repository gebaut: Während des Builds lieferte
#             der laufende Dienst ein halb gebautes Frontend aus, und bei einem
#             Rollback blieb das neue Frontend stehen. Beim ersten Lauf wird
#             ein vorhandener, zum Commit passender Build ohne Neukompilieren
#             ins neue Format übernommen.
#          3) ROLLBACK NACH MIGRATION: OxiCloud verweigert den Start, wenn die
#             DB Migrationen enthält, die die Binary nicht kennt. Ein reines
#             Binary-Rollback hilft dann nicht. Neu: AUTO_RESTORE_DB_ON_ROLLBACK
#             (Standard false). Bei true wird die betroffene DB umbenannt (nicht
#             gelöscht), das Backup von unmittelbar vor der Migration
#             eingespielt und danach auf current-good zurückgerollt. Bei false
#             gibt das Script die genauen Befehle dafür aus.
#          4) KONFIGURATIONSDATEI /etc/oxicloud/install.conf (root, 600): Wird
#             beim ersten Lauf aus dem Konfigurationsblock erzeugt; danach gelten
#             ihre Werte. Ein Script-Update ist damit nur noch Datei austauschen.
#             Neue Einstellungen späterer Versionen werden samt Erklärung
#             ergänzt. "--import-config ALTES_SCRIPT" übernimmt die Werte aus
#             dem Konfigurationsblock einer älteren Script-Version. Die Datei
#             wird nur geladen, wenn sie root gehört und für niemanden sonst
#             beschreibbar ist (sie wird als root ausgeführt).
#          5) RUHIGERE LÄUFE: Node-/Rust-Updates und "apt-get update" nur noch,
#             wenn ohnehin gebaut wird. Ein neues Rust-Release erzwingt keinen
#             kompletten Neubau mehr (REBUILD_ON_TOOLCHAIN_UPDATE, Standard
#             false). pg_dump nur bei ausstehenden Migrationen - bisher lief es
#             bei jedem Lauf, und nach DB_BACKUP_KEEP Läufen ohne Änderung war
#             das wichtige Backup vor der letzten Migration wegrotiert. Der
#             Storage-Pfad wird nicht mehr bei jedem Lauf per "chown -R"
#             durchlaufen (setzte bei allen Nutzerdateien den ctime neu).
#             Speicherplatz-Abbruch nur noch bei anstehendem Build.
#          6) FORTSCHRITTSANZEIGE: Schritte [n/N] mit Dauer, Zeitübersicht am
#             Ende, Dauer des letzten Laufs bei langen Schritten
#             (/etc/oxicloud/.phase-times). Im Terminal zeigt der Build eine
#             mitlaufende Zeile (Crates, aktuelles Crate, Laufzeit); das Log
#             bleibt vollständig und frei von Steuerzeichen. PROGRESS=auto|on|off.
#          7) DB-Backups unter /var/backups/oxicloud (BACKUP_DIR) statt unter
#             /etc/oxicloud - /etc wird oft versioniert (etckeeper) oder
#             mitgesichert. Vorhandene Backups werden einmalig verschoben.
#          8) Wird der Lauf abgebrochen, nachdem das Script den Dienst gestoppt
#             hat, versucht der EXIT-Trap ihn wieder zu starten.
#          9) runuser statt sudo (Paket sudo wird nicht mehr benötigt),
#             Aufrufoptionen --dry-run / --import-config / --help, STORAGE_DIR
#             ist jetzt einstellbar, Zusammenfassung unterscheidet zwischen
#             "aktualisiert" und "unverändert".
#   1.27 - Security- und Robustheits-Review:
#          SICHERHEIT
#          1) DB-Passwort steht nicht mehr in der Zusammenfassung und damit
#             nicht mehr im Install-Log. Das Log ist jetzt nur für root lesbar
#             (600, auch nach logrotate). ACHTUNG: Ältere Logs enthalten das
#             Passwort noch - siehe Hinweis am Ende des ersten Laufs.
#          2) DB-Passwort taucht nicht mehr in Prozess-Kommandozeilen auf (ps,
#             /proc/*/cmdline): CREATE/ALTER ROLE gehen per stdin an psql,
#             DATABASE_URL wird für Migration und Build per stdin übergeben
#             statt im "bash -c"-String.
#          3) systemd-Unit: Der Dienst darf nur noch in den Storage-Pfad
#             schreiben (ReadWritePaths ohne ${OXICLOUD_HOME}). Vorher konnte
#             ein kompromittierter Dienst seine eigene Binary, den Quellcode
#             und die Rust-Toolchain verändern. Geprüft am OxiCloud-Quellcode:
#             Uploads, Suchindex, Cache und JWT-Secret liegen standardmäßig im
#             Storage-Pfad, Temp-Dateien im (privaten) Temp-Verzeichnis.
#          4) Zusätzliche systemd-Härtung (SERVICE_HARDENING, Standard true).
#             Ändert sich die Unit, wird der Dienst jetzt neu gestartet und per
#             Health-Check geprüft (vorher wirkte eine geänderte Unit erst beim
#             nächsten Neustart). Antwortet er danach nicht, wird die vorherige
#             Unit automatisch wiederhergestellt.
#          5) NodeSource ohne "curl | bash": Repository und Signaturschlüssel
#             werden direkt eingerichtet (Signed-By, apt prüft die Signatur).
#          6) Build-Fallback bei veralteter Cargo.lock: nur noch, wenn cargo
#             wirklich "--locked was passed" meldet, und ohne
#             "cargo generate-lockfile" (das hob ALLE Abhängigkeiten ungeprüft
#             auf die neueste Version). Stattdessen ergänzt ein Build ohne
#             --locked nur das Fehlende; Cargo.lock wird danach zurückgesetzt.
#          7) Webhook-Text wird per jq korrekt als JSON kodiert; sqlx-cli wird
#             mit --locked installiert.
#          FEHLER
#          8) set_env_var(): Werte mit "#" (z. B. URL mit Fragment) ließen sed
#             scheitern und brachen das Script ab. Jetzt awk statt sed.
#          9) "ABBRUCH: unerwarteter Fehler" erschien fälschlich auch bei
#             gewollten Abbrüchen nach einer fehlgeschlagenen Migration.
#          10) RAM wird gerundet (16-GB-Maschine galt bisher als "15 GB").
#          11) Build-Swap: eigene Datei (${OXICLOUD_HOME%/*}/oxicloud-build.swap)
#             statt /swapfile, kein /etc/fstab-Eintrag mehr. Vorher konnte ein
#             vorhandener, inaktiver /swapfile samt fstab-Eintrag überschrieben
#             und gelöscht werden. Funktioniert jetzt auch auf btrfs; schlägt
#             swapon fehl, wird ohne Swap weitergebaut statt abzubrechen.
#          12) Schlägt das Tarball-Backup vor dem Leeren von ${OXICLOUD_HOME}
#             fehl, bricht das Script jetzt ab, statt trotzdem zu löschen.
#   1.26 - Zusammenfassung zeigt jetzt den Stand der .env: "keine Änderungen
#          erforderlich", "N neue Variable(n) ergänzt (davon M noch nicht
#          übersetzt)", "neu angelegt" oder "umgebaut", dazu die verwaltete
#          Sprache. Hat sich die example.env im Repository seit dem letzten
#          Lauf geändert (Prüfsumme in /etc/oxicloud/.env-template.sha256)
#          oder kennt die Übersetzung (ENV_LANGUAGE) Variablen noch nicht,
#          erscheint am Ende ein Hinweis mit den Namen und der Empfehlung,
#          die neue Fassung übersetzen zu lassen.
#   1.25 - BUGFIX stiller Abbruch: Das Script endete direkt nach "Basis-
#          Abhängigkeiten sind vorhanden" ohne jede Meldung. Ursache war die
#          Selbstprüfung auf eine neuere Script-Version: Die von GitHub
#          geladene Fassung wurde per "printf | grep -m1" durchsucht; seit
#          das Script größer als 64 KB ist (Pipe-Puffer), bekam printf nach
#          dem ersten Treffer ein SIGPIPE, und "set -o pipefail" beendete das
#          Script kommentarlos (Exit 141). Jetzt Here-String statt Pipe. Die
#          gleiche Falle bei der Auswertung einer fehlgeschlagenen Migration
#          (kein Treffer = stiller Abbruch statt Fehlermeldung) ist ebenfalls
#          behoben. Zusätzlich meldet ein ERR-Trap künftig jeden unerwarteten
#          Abbruch mit Zeilennummer, statt still zu enden.
#   1.24 - Ruhigere Läufe, wenn nichts ansteht:
#          1) BUGFIX Paketprüfung: Pakete, die von einem anderen installierten
#             Paket bereitgestellt werden (dpkg "Provides"), gelten jetzt als
#             vorhanden. Unter Debian 13 ist postgresql-contrib virtuell
#             (bereitgestellt von "postgresql"), wurde deshalb bei jedem Lauf
#             als fehlend gemeldet und löste unnötig apt-get update/install aus.
#          2) Der ausführliche Ressourcen-Hinweis zum Kompilieren erscheint nur
#             noch, wenn tatsächlich gebaut wird. Sonst steht am Anfang nur
#             eine kurze Zeile mit CPU/RAM/Speicher.
#   1.23 - BUGFIX Update-Hinweis: Er erschien auch, wenn auf GitHub eine
#          ÄLTERE Version lag, und zeigte nach einem lokalen Script-Update
#          bis zu UPDATE_CHECK_INTERVAL_HOURS lang einen veralteten Stand aus
#          dem Cache (z. B. "lokal 1.22, dort 1.20", obwohl auf GitHub schon
#          1.22 lag). Jetzt werden Versionen der Größe nach verglichen
#          (sort -V); ein Hinweis kommt nur bei einer NEUEREN Version auf
#          GitHub. Ist lokal neuer, gibt es nur eine kurze Info-Zeile. Der
#          Cache speichert zusätzlich die lokale Version; nach einem
#          Script-Update wird sofort neu geprüft. Alte Cache-Dateien werden
#          dadurch automatisch erneuert.
#   1.22 - Neue Einstellung ENV_LANGUAGE ("" | "de" | "en") für die Sprache
#          der Erklärungstexte in /etc/oxicloud/.env. Bei "de" dient
#          ENV_TEMPLATE_DIR/example.env.de als Vorlage. Eine bestehende .env
#          wird einmalig auf diese Vorlage umgebaut; dabei bleiben alle
#          eigenen Werte erhalten - das Script vergleicht vorher/nachher die
#          wirksamen Einstellungen und behält bei jeder Abweichung die alte
#          .env. Eine Markierungszeile merkt sich die Sprache; danach werden
#          nur noch neue Variablen ergänzt, in der gewählten Sprache, und wo
#          es noch keine Übersetzung gibt, mit englischem Text samt Hinweis.
#          Ein Sprachwechsel baut die .env erneut (geprüft) um. Standard ""
#          = Verhalten wie 1.21.
#   1.21 - BUGFIX .env-Abgleich: Bisher wurden aus example.env nur AKTIVE
#          Variablen (KEY=...) in eine bestehende .env übernommen. Die
#          meisten Einstellungen stehen in der Vorlage aber auskommentiert
#          (#KEY=...) mit Erklärung darüber und kamen dadurch nie in die
#          .env - man sah also gar nicht, welche Optionen es gibt. Jetzt
#          wird jede Variable der Vorlage, die in der .env weder aktiv noch
#          auskommentiert vorkommt, samt Erklärungstext ergänzt, in genau
#          der Form wie in der Vorlage (aktiv bleibt aktiv, auch mit leerem
#          Wert; auskommentiert bleibt auskommentiert). Bestehende Werte
#          werden nie verändert. Die Vorlage wird jetzt unter example.env,
#          .env.example und env.example gesucht; fehlt sie, bricht das
#          Script nicht mehr ab, sondern meldet es. Parser in POSIX-awk
#          (auch mawk), CRLF-Zeilenenden und "export KEY=" werden erkannt.
#   1.20 - Behandlung von "migration X was previously applied but has been
#          modified" (sqlx-Checksummen-Mismatch). Tritt auf, weil dieses
#          Script standardmäßig ungepinnt dem main-Branch folgt und Upstream
#          gelegentlich eine BEREITS ausgelieferte Migration nachträglich
#          umschreibt (z.B. reiner Performance-Rewrite bei nachgewiesener
#          Idempotenz). sqlx bricht in diesem Fall absichtlich ab - das ist
#          ein Sicherheitsmechanismus und kein Bug, denn ob eine geänderte
#          Migration wirklich nur ein harmloser Rewrite war oder tatsächlich
#          die Semantik geändert hat, kann das Script nicht automatisch
#          beurteilen. Standardverhalten bleibt daher unverändert: Abbruch
#          mit klarer Fehlermeldung samt Handlungsanweisung. Wer bewusst
#          entscheidet, dass nachträglich geänderte main-Branch-Migrationen
#          bei sich automatisch neu angewendet werden sollen (z.B. weil
#          ohnehin schon vor jeder Migration ein DB-Backup existiert), kann
#          das jetzt per neuem Schalter AUTO_REPAIR_MODIFIED_MIGRATIONS=true
#          aktivieren - analog zum bestehenden DRY_RUN-Muster explizit
#          opt-in, Standard bleibt false. Die dabei jeweils betroffene
#          Migrationsversion wird aus der sqlx-Fehlermeldung geparst, ihr
#          Tracking-Eintrag in _sqlx_migrations gelöscht und die Migration
#          danach einmal erneut ausgeführt. Das eigentlich robustere Mittel
#          gegen dieses Szenario - OXICLOUD_VERSION_PIN auf einen festen
#          Release-Tag setzen, da Upstream Migrationen in Tags nicht mehr
#          nachträglich anfasst - wird in der Warnmeldung weiterhin aktiv
#          empfohlen, unabhängig davon ob AUTO_REPAIR_MODIFIED_MIGRATIONS
#          gesetzt ist.
#   1.19 - Der Hinweis auf eine neuere Script-Version (CHECK_FOR_UPDATES,
#          siehe 1.16) stand bisher nur mitten im scrollenden Lauf-Output,
#          direkt nach dem Preflight-Check. Im finalen Zusammenfassungsblock
#          am Scriptende - dem Teil, den man beim normalen Durchlauf
#          tatsächlich anschaut - tauchte er nicht mehr auf und ging damit
#          leicht unter, ohne dass man Grund hätte, extra ins Install-Log
#          zu schauen. Der Hinweis wird jetzt zusätzlich am Ende in der
#          Zusammenfassung wiederholt. Damit das auch dann noch funktioniert,
#          wenn der eigentliche GitHub-Abruf in diesem Lauf wegen
#          UPDATE_CHECK_INTERVAL_HOURS übersprungen wurde (Cache greift),
#          speichert die Cache-Datei jetzt zusätzlich zum Zeitstempel
#          (weiterhin Zeile 1, unverändertes Format) in Zeile 2 die zuletzt
#          bekannte Remote-Version - ein an einem Vortag gefundener Hinweis
#          bleibt so auch an den Tagen sichtbar, an denen selbst nicht neu
#          geprüft wird, bis entweder lokal aktualisiert wird oder ein
#          neuer echter Check dieselbe Version bestätigt.
#   1.18 - Review-Runde mit folgenden Fixes/Verbesserungen:
#          1) BUGFIX: Ermittlung des "latest"-GitHub-Release
#             (OXICLOUD_VERSION_PIN=latest) war unter "set -e -o pipefail"
#             NICHT gegen einen fehlschlagenden curl abgesichert (im
#             Gegensatz zur analogen, in 1.11 bereits gefixten Node-LTS-
#             Ermittlung). Schlug curl fehl (kein Internet, GitHub down,
#             Rate-Limit), brach die Pipe sofort und stillschweigend ab,
#             OHNE die eigentlich vorgesehene Fehlermeldung darunter jemals
#             zu erreichen. Jetzt mit "|| true" abgesichert, wie beim
#             Node-Fix; die bestehende Fehlerbehandlung greift wie geplant.
#          2) Verifizierung der benötigten Programme (git, curl, jq, openssl,
#             psql, node, npm, cargo) lief bisher NACH dem DB-Backup und der
#             Migration - fehlte eines davon, war der Lauf an dieser Stelle
#             schon mit einem unklaren Fehler gescheitert, bevor die
#             eigentlich freundliche Prüfung greifen konnte. Jetzt direkt
#             nach dem Preflight-Check, also VOR jeder Nutzung von psql/
#             cargo/etc.
#          3) Optionales GITHUB_TOKEN (Konfigurationsblock): wird, falls
#             gesetzt, als "Authorization: token ..."-Header an beide
#             GitHub-API-Aufrufe (Update-Check + OXICLOUD_VERSION_PIN=latest)
#             angehängt. Vermeidet, dass häufige automatisierte Läufe (Cron)
#             derselben IP ins anonyme GitHub-Rate-Limit (60 Requests/h)
#             laufen - was dank Fix 1) jetzt zwar nicht mehr hart abbricht,
#             aber weiterhin unschön wäre.
#          4) Automatischer Swapfile-Schutz wird jetzt NUR noch angelegt,
#             wenn tatsächlich ein Rebuild ansteht (NEED_BUILD=1). Vorher
#             wurde er bei knappem RAM bei JEDEM Lauf angelegt und am Ende
#             wieder entfernt, auch wenn gar nicht gebaut wurde - unnötiger
#             I/O-Aufwand bei reinen "nichts geändert"-Läufen.
#          5) Swapfile-Cleanup läuft jetzt über den bestehenden EXIT-Trap
#             (cleanup_on_exit, ersetzt/ergänzt notify_on_failure), nicht
#             mehr nur am glücklichen Skriptende. Vorher blieb ein
#             automatisch angelegter Swapfile bei jedem früheren Abbruch
#             (DB-Backup fehlgeschlagen, Migration fehlgeschlagen,
#             Health-Check fehlgeschlagen) dauerhaft aktiv + in /etc/fstab
#             eingetragen.
#          6) Neuer Symlink "current-good" neben "current": wird NUR nach
#             einem erfolgreichen Health-Check aktualisiert. Automatisches
#             Rollback zielt jetzt auf current-good statt auf "das zuletzt
#             modifizierte andere Release" - vorher war nicht sichergestellt,
#             dass das Rollback-Ziel selbst jemals gesund lief (Risiko bei
#             zwei aufeinanderfolgenden kaputten Commits).
#          7) Health-Check akzeptiert jetzt konfigurierbar entweder einen
#             dedizierten Endpoint (HEALTH_CHECK_PATH) oder "/", und
#             akzeptiert per HEALTH_CHECK_EXPECTED_CODES eine Liste
#             erwarteter HTTP-Codes statt nur 2xx via "curl -f" - vermeidet
#             Fehlalarme bei Diensten, die z.B. mit 301/401 auf "/" antworten.
#          8) Firewall-Hinweis (ufw) prüft jetzt zuerst, ob ufw überhaupt
#             AKTIV ist, bevor er vor einem "nicht freigegebenen Port" warnt -
#             vorher wurde bei inaktivem ufw fälschlich gewarnt, obwohl in
#             dem Fall gar nichts blockiert wird.
#          9) Vor dem Leeren eines nicht-leeren, aber noch nicht als
#             Git-Repo erkannten OXICLOUD_HOME wird jetzt zusätzlich ein
#             Tarball-Backup unter /etc/oxicloud/pre-clone-backups angelegt
#             (statt kommentarlosem "rm -rf") - konsistent zum sonstigen
#             Vorsichtsprinzip des Scripts (Backups vor .env/Unit/fstab).
#          10) set_env_var() escaped den Ersetzungswert jetzt für sed
#              (Sonderzeichen &, /, \\), damit z.B. eine ENV_OVERRIDE_BASE_URL
#              mit Sonderzeichen nicht zu einer fehlerhaften/kaputten .env
#              führt.
#          11) /etc/oxicloud selbst bekommt jetzt chmod 750 (vorher keine
#              expliziten Rechte) - verbirgt zumindest das Directory-Listing
#              (z.B. Dateinamen der DB-Backups) vor anderen lokalen Usern,
#              analog zum bestehenden Schutz von .env (640) und
#              .db_password (600).
#          12) ACTUAL_DISK_GB fällt jetzt sauber auf 0 zurück, falls die
#              df-Ermittlung eine leere Zeichenkette liefert (z.B. exotischer
#              OXICLOUD_HOME-Pfad), statt den späteren Integer-Vergleich mit
#              "integer expression expected" abstürzen zu lassen.
#          13) Neuer optionaler DRY_RUN-Modus (Standard false): loggt alle
#              destruktiven/ändernden Schritte (chown, git reset --hard,
#              Build, systemd restart, Swap/Firewall-Änderungen) nur, statt
#              sie auszuführen - nützlich zum Testen von Konfigurations-
#              änderungen ohne echten Effekt auf das System.
#   1.17 - Selbstheilung, falls "cargo build --release --locked" fehlschlägt,
#          weil die eingecheckte Cargo.lock nicht mehr zur Cargo.toml passt
#          (z.B. weil Upstream im main-Branch eine Abhängigkeit geändert/
#          hinzugefügt hat, ohne die Lockfile neu zu committen). Da dieses
#          Script standardmäßig ungepinnt dem main-Branch folgt, kann das
#          jederzeit erneut auftreten ("cannot update the lock file ...
#          because --locked was passed"). Der erste Build-Versuch bleibt
#          bewusst strikt mit "--locked" (damit ein "echter" Kompilierfehler
#          weiterhin sofort auffällt und nicht durch automatisches Neu-
#          Lock'en verschleiert wird). Schlägt er fehl, wird NUR die Lockfile
#          neu erzeugt (cargo generate-lockfile) und der Build danach genau
#          einmal erneut mit --locked versucht. Schlägt auch dieser zweite
#          Versuch fehl, liegt es an etwas anderem, und das Script bricht
#          regulär ab (set -e).
#   1.16 - Optionale Selbstprüfung auf neuere Script-Version (CHECK_FOR_UPDATES,
#          Standard true): vergleicht die Versionsnummer im main-Branch von
#          https://github.com/roswitina/oxicloud-install mit der lokal
#          laufenden SCRIPT_VERSION und gibt ggf. einen Hinweis aus - rein
#          informativ, lädt/ersetzt nichts automatisch. Fehlertolerant
#          (kein Abbruch bei fehlendem Internet/curl), auf höchstens einen
#          echten Check pro UPDATE_CHECK_INTERVAL_HOURS (Standard 24)
#          begrenzt, per CHECK_FOR_UPDATES=false komplett abschaltbar.
#   1.15 - Vier Verbesserungen nach Review:
#          1) Health-Check nach Rebuild wird jetzt übersprungen (mit klarer
#             Meldung), falls ENV_OVERRIDE_SERVER_HOST auf einen Wert
#             gesetzt ist, der NICHT 0.0.0.0/::/leer ist - z.B. eine feste
#             Interface-IP. In dem Fall lauscht der Dienst nicht (mehr) auf
#             127.0.0.1, der bisherige Health-Check hätte dort IMMER
#             fehlgeschlagen und bei jedem Rebuild fälschlich ein Rollback
#             ausgelöst, obwohl der Dienst einwandfrei läuft.
#          2) Health-Check läuft jetzt auch beim ALLERERSTEN Lauf (vorher
#             nur ab dem zweiten, weil da noch kein Rollback-Ziel existiert).
#             Schlägt er beim Erstlauf fehl, gibt es zwar kein Release zum
#             Zurückrollen, aber wenigstens eine deutliche Fehlermeldung
#             statt der bisherigen stillen Erfolgsmeldung trotz kaputtem
#             Dienst.
#          3) Tote Variable ROLLBACK_TRIGGERED entfernt (wurde gesetzt, aber
#             nie gelesen) - stattdessen fließt ein tatsächlich erfolgtes
#             Rollback jetzt in die Webhook-Fehlermeldung mit ein.
#          4) chown -R auf ${OXICLOUD_HOME} lief bisher bei JEDEM Lauf
#             bedingungslos, auch wenn ohnehin schon alles korrekt gehörte -
#             unnötig teuer bei großen Verzeichnissen (releases/, target/,
#             node_modules/). Jetzt wird zuerst geprüft, ob überhaupt etwas
#             falsch gehört, chown läuft nur noch wenn nötig.
#   1.14 - backup_file() (nutzt für .env, systemd-Unit, /etc/fstab) bereinigt
#          jetzt alte Zeitstempel-Backups (GENERIC_BACKUP_KEEP, Standard 10),
#          analog zu DB_BACKUP_KEEP/KEEP_RELEASES.
#   1.13 - Sieben Robustheits-Verbesserungen nach Review (Health-Check +
#          Rollback, DB-Backup vor Migration, Logrotate, git fetch+reset
#          statt pull, harter Disk-Abbruch vor Build, Firewall-Hinweis,
#          Webhook-Benachrichtigung bei Fehlschlag).
#   1.12 - "sudo" fehlte in der Preflight-Paketliste (LXC-Minimal-Templates).
#   1.11 - Node-LTS-Ermittlung gegen fehlschlagenden curl abgesichert,
#          DB-Passwort wird bei JEDEM Lauf durchgesetzt (ALTER ROLE),
#          DATABASE_URL wandert aus dem systemd-Unit-File (644) in die
#          restriktiver geschützte .env (640).
#
# Tested target: Debian/Ubuntu with systemd
# Requires: root privileges
#
# What this script does (Ablauf ab 1.28):
#   [1] Vorbereitung: Basis-Pakete, Hinweis auf neuere Script-Version.
#   [2] Quellcode: Systembenutzer, Klonen/Aktualisieren (main-Branch oder
#       OXICLOUD_VERSION_PIN), Entscheidung ob gebaut werden muss.
#   [3] Werkzeuge: Rust (rustup), sqlx-cli; Node.js nur wenn gebaut wird.
#   [4] Datenbank: PostgreSQL-Rolle/-Datenbank, stabiles Passwort.
#   [5] Konfiguration: /etc/oxicloud/.env (Abgleich mit der Vorlage, Sprache,
#       siehe ENV_LANGUAGE), /etc/oxicloud/install.conf ergänzen.
#   [6] Build (nur bei Änderungen): Frontend + Release-Binary, abgelegt als
#       eigenes Release-Verzeichnis. Der laufende Dienst bleibt unberührt.
#   [7] Bereitstellung: Dienst stoppen, DB-Backup + Migration (nur falls
#       nötig), "current" umschalten, systemd-Unit, Dienst starten.
#   [8] Prüfung: Health-Check, bei Fehler automatisches Rollback auf
#       "current-good"; alte Releases/Backups aufräumen.
#
# Idempotent: safe to re-run. DB password and .env values persist across runs.
#
# Alle Ausgaben werden zusätzlich (anhängend) protokolliert in:
#   /var/log/oxicloud-install.log
#
# Aufruf:
#   sudo bash install-oxicloud.sh                 normaler Lauf
#   sudo bash install-oxicloud.sh --dry-run       nur anzeigen, nichts ändern
#   sudo bash install-oxicloud.sh --import-config /pfad/zum/alten/install-oxicloud.sh
#                                                 Einstellungen eines älteren
#                                                 Scripts nach install.conf übernehmen
#
set -euo pipefail

# Script-Version (siehe Header-Kommentar oben). Steht bewusst NICHT im
# Konfigurationsblock, damit install.conf sie nie überschreibt.
SCRIPT_VERSION="1.31"

### ---- Configuration (adjust as needed) ------------------------------------
# Ab 1.28 werden diese Werte beim ersten Lauf nach /etc/oxicloud/install.conf
# übernommen. Danach bitte DORT ändern - Änderungen hier wirken nur noch für
# Einstellungen, die in install.conf fehlen.
OXICLOUD_USER="oxicloud"
OXICLOUD_HOME="/opt/oxicloud"
OXICLOUD_PORT="8086"
DB_NAME="oxicloud"
DB_USER="oxicloud"
# HINWEIS: DioCrafts/OxiCloud und AtalayaLabs/OxiCloud sind aktuell beide
# aktiv und mit identischem Release-Stand. Bitte einmal selbst verifizieren,
# welcher Remote für euch "der kanonische" ist, bevor ihr produktiv darauf
# setzt. Standardmäßig auf AtalayaLabs umgestellt.
REPO_URL="https://github.com/AtalayaLabs/OxiCloud.git"

# Ablage der Nutzerdaten (OXICLOUD_STORAGE_PATH). Am besten auf einer eigenen
# Platte/Partition.
STORAGE_DIR="/mnt/oxicloud-data/storage"

# Simulationsmodus: true = keine echten Änderungen am System, nur Logging.
# Alternativ beim Aufruf: --dry-run
DRY_RUN=false

# Wie viele Release-Verzeichnisse behalten werden (für manuelles Rollback).
# "current" und "current-good" bleiben immer erhalten. 0 = nie aufräumen.
KEEP_RELEASES=5

# Versionen festnageln (optional). Leer lassen ("") = jeweils automatisch neueste Version verwenden.
NODE_VERSION_PIN=""
RUST_VERSION_PIN=""

# Soll ein neues Rust-Release (rustup update) einen kompletten Neubau auslösen?
#   false = Rust wird nur aktualisiert, wenn ohnehin gebaut wird (Standard).
#   true  = bei jedem Lauf "rustup update"; neue Version -> Neubau (bis 1.27).
REBUILD_ON_TOOLCHAIN_UPDATE=false

# Sprache der Erklärungstexte in /etc/oxicloud/.env (optional, neu in 1.22).
#   ""   = .env wird nicht umgebaut, fehlende Variablen kommen mit dem Text
#          der englischen example.env aus dem Repository dazu.
#   "de" = deutsche .env. Vorlage: ENV_TEMPLATE_DIR/example.env.de. Eine
#          bestehende .env wird einmalig auf diese Vorlage umgebaut - alle
#          eigenen Werte bleiben erhalten (geprüft). Danach werden nur noch
#          neue Variablen ergänzt (auf Deutsch, falls schon übersetzt, sonst
#          auf Englisch mit Hinweis "noch nicht übersetzt").
#   "en" = englische .env im Aufbau der example.env (gleiches Verfahren).
ENV_LANGUAGE="de"
ENV_TEMPLATE_DIR="/etc/oxicloud"

# .env-Werte gezielt überschreiben (optional). Leer lassen ("") = den Wert
# aus example.env unverändert übernehmen.
#   ENV_OVERRIDE_SERVER_HOST: Adresse, auf der OxiCloud lauscht.
#     "0.0.0.0"   = alle Schnittstellen - nötig, wenn der Reverse Proxy auf
#                   einem ANDEREN Rechner läuft (z. B. Nginx Proxy Manager).
#     "127.0.0.1" = nur lokal - wenn der Proxy auf derselben Maschine läuft.
#   ENV_OVERRIDE_BASE_URL: öffentliche Adresse, wie sie im Browser steht,
#     z. B. "https://cloud.example.com". Hinter einem Proxy PFLICHT - sonst
#     schlägt die Anmeldung über die Domain fehl.
ENV_OVERRIDE_SERVER_HOST=""
ENV_OVERRIDE_BASE_URL=""

# Reverse Proxy (neu in 1.29): IP-Adresse(n) des Proxys, durch Leerzeichen
# getrennt, auch als Netz (z. B. "192.168.1.20" oder "192.168.1.20 fd00::20"
# oder "10.0.0.0/24"). Wirkung:
#   - OXICLOUD_TRUST_PROXY_CIDR wird gesetzt: OxiCloud übernimmt die echte
#     Client-IP (X-Forwarded-For) nur von diesen Adressen. Ohne das gelten
#     Rate-Limits und Konto-Sperren für alle Benutzer gemeinsam (alle kommen
#     scheinbar vom Proxy), und im Log stehen keine echten Client-IPs.
#   - Mit RESTRICT_PORT_TO_PROXY=true ist der OxiCloud-Port im Netz NUR für
#     diese Adressen erreichbar (eigene nftables-Tabelle, betrifft nur diesen
#     Port - SSH usw. bleiben unberührt).
# Leer = kein Proxy (nichts davon wird eingerichtet).
REVERSE_PROXY_IPS=""
RESTRICT_PORT_TO_PROXY=true

# OxiCloud-Version festnageln (optional). Leer lassen ("") = immer der
# neueste Stand des main-Branches. "latest" = neuestes GitHub-Release.
# "vX.Y.Z" = exakt dieser Tag.
# EMPFEHLUNG: Für produktive Instanzen einen festen Tag setzen. Auf dem
# main-Branch kann Upstream eine bereits ausgelieferte Migration nachträglich
# umschreiben (siehe AUTO_REPAIR_MODIFIED_MIGRATIONS).
OXICLOUD_VERSION_PIN=""

# WASM-Plugin-Runtime (Extism) aktivieren. Erfordert das Cargo-Feature
# "plugins" beim Bauen.
ENABLE_PLUGINS=false

# Optionaler Webhook, der bei einem fehlgeschlagenen Lauf (Exit-Code != 0)
# aufgerufen wird. Leer lassen ("") = keine Benachrichtigung (Standard).
NOTIFY_WEBHOOK_URL=""

# Wie viele Zeitstempel-Backups PRO DATEI behalten werden (.env, systemd-
# Unit, install.conf). 0 = keine Bereinigung.
GENERIC_BACKUP_KEEP=10

# Ablage für Datenbank-Backups (db/) und Sicherungen vor dem Klonen
# (pre-clone/). Nur für root lesbar.
BACKUP_DIR="/var/backups/oxicloud"

# Wie viele Datenbank-Backups (pg_dump, vor jeder Migration) behalten werden.
# 0 = keine Bereinigung.
DB_BACKUP_KEEP=10

# Automatische Reparatur einer sqlx-Fehlermeldung der Form
# "migration X was previously applied but has been modified" (tritt nur auf
# dem main-Branch auf, wenn Upstream eine schon angewendete Migration
# nachträglich ändert). false = Abbruch mit Anleitung (Standard). true =
# Tracking-Eintrag löschen und Migration mit neuem Inhalt erneut ausführen.
# ACHTUNG: true hebt genau den Schutz auf, den sqlx hier bietet. Der robustere
# Weg bleibt OXICLOUD_VERSION_PIN auf einen festen Release-Tag.
AUTO_REPAIR_MODIFIED_MIGRATIONS=false

# Was tun, wenn das neue Release nach einer Migration den Health-Check nicht
# besteht? Die alte Binary startet mit dem neuen Schema nicht.
#   false = nichts automatisch zurücksetzen, genaue Anleitung ausgeben.
#   true  = betroffene DB umbenennen (bleibt erhalten), Backup von direkt vor
#           der Migration einspielen, auf current-good zurückrollen.
#           Daten, die das neue Release in den Sekunden seines Startversuchs
#           geschrieben hat, liegen dann nur in der umbenannten DB.
AUTO_RESTORE_DB_ON_ROLLBACK=false

# Unterhalb dieser freien GB unter ${OXICLOUD_HOME%/*} bricht das Script vor
# einem Build hart ab.
DISK_ABORT_THRESHOLD_GB=5

# Größe des vorübergehenden Swaps beim Build auf Maschinen mit wenig RAM.
SWAP_SIZE_GB=8

# Wie oft (im 2-Sekunden-Abstand) der Health-Check nach einem Neustart
# versucht wird, bevor zurückgerollt wird.
HEALTH_RETRIES=10

# Health-Check-Konfiguration: Pfad und akzeptierte HTTP-Statuscodes (durch
# Leerzeichen getrennt).
HEALTH_CHECK_PATH="/"
HEALTH_CHECK_EXPECTED_CODES="200 301 302 401"

# Prüft (höchstens alle UPDATE_CHECK_INTERVAL_HOURS Stunden), ob auf GitHub
# eine neuere Version dieses Scripts liegt - reine Information.
CHECK_FOR_UPDATES=true
UPDATE_CHECK_REPO="roswitina/oxicloud-install"
UPDATE_CHECK_BRANCH="main"
UPDATE_CHECK_INTERVAL_HOURS=24

# Optionales GitHub-Token, nur zum Anheben des anonymen Rate-Limits. Steht ab
# 1.28 in install.conf (nur für root lesbar).
GITHUB_TOKEN=""

# Zusätzliche systemd-Härtung der OxiCloud-Unit (1.27). Prüfen mit:
#   systemd-analyze security oxicloud
# Startet der Dienst damit nicht (z. B. unprivilegierter LXC-Container),
# stellt das Script die vorherige Unit wieder her. Dann hier false setzen.
SERVICE_HARDENING=true
# Weitere Pfade, in die der Dienst schreiben darf (durch Leerzeichen getrennt),
# z. B. für OXICLOUD_TEMP_DIR, OXICLOUD_CHUNK_DIR oder ein lokales Storage-
# Backend außerhalb von STORAGE_DIR.
SERVICE_EXTRA_RW_PATHS=""

# Fortschrittsanzeige im Terminal:
#   auto = mitlaufende Zeile nur, wenn das Script in einem Terminal läuft
#   on   = immer versuchen      off = nie (nur Schrittzähler und Zeiten)
PROGRESS=auto
### ---------------------------------------------------------------------------

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]:-$0}" 2>/dev/null || true)"
CONFIG_DIR="/etc/oxicloud"
INSTALL_CONF="${CONFIG_DIR}/install.conf"

# ---- Aufrufoptionen ---------------------------------------------------------
CLI_DRY_RUN=""
IMPORT_CONFIG_FROM=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) CLI_DRY_RUN=true; shift ;;
    --import-config)
      [[ $# -ge 2 ]] || { echo "Fehler: --import-config braucht den Pfad zum alten Script." >&2; exit 2; }
      IMPORT_CONFIG_FROM="$2"; shift 2 ;;
    -h|--help)
      sed -n '/^# Aufruf:/,/^set -euo pipefail/p' "${SCRIPT_PATH}" 2>/dev/null | sed '$d; s/^# \{0,1\}//'
      exit 0 ;;
    *) echo "Unbekannte Option: $1 (siehe --help)" >&2; exit 2 ;;
  esac
done

if [[ $EUID -ne 0 ]]; then
  echo "Bitte als root bzw. mit sudo ausführen." >&2
  exit 1
fi

# ---- Konfigurationsdatei (neu in 1.28) --------------------------------------
# Liest den Konfigurationsblock eines Scripts (dieses oder ein älteres) als
# Text: alles zwischen "### ---- Configuration" und der nächsten "### ----"-Zeile.
config_block_of() {
  awk '/^### ---- Configuration/ { inb = 1; next } inb && /^### ----/ { exit } inb { print }' "$1"
}
# Namen aller Einstellungen im eigenen Konfigurationsblock.
CONFIG_KEYS=""
if [[ -r "${SCRIPT_PATH}" ]]; then
  CONFIG_KEYS="$(config_block_of "${SCRIPT_PATH}" | grep -oE '^[A-Z_][A-Z0-9_]*=' | tr -d '=' | tr '\n' ' ')"
fi

# Übernimmt Werte aus dem Konfigurationsblock eines älteren Scripts. Es werden
# nur einfache Zuweisungen übernommen (KEY="text" oder KEY=wort, ohne $, `, \),
# nur für bekannte Einstellungen - der Inhalt wird NICHT ausgeführt.
# Ausgabe: KEY<TAB>WERT je Zeile.
import_config_values() {
  config_block_of "$1" | awk -v keys=" ${CONFIG_KEYS} " '
    match($0, /^[A-Z_][A-Z0-9_]*=/) {
      k = substr($0, 1, RLENGTH - 1); v = substr($0, RLENGTH + 1)
      if (index(keys, " " k " ") == 0) next
      sub(/[ \t]+#.*$/, "", v)
      if (v ~ /^"[^"$`\\]*"$/) v = substr(v, 2, length(v) - 2)
      else if (v !~ /^[A-Za-z0-9_.\/:@+-]*$/) next
      printf "%s\t%s\n", k, v
    }'
}

# Schreibt install.conf aus dem eigenen Konfigurationsblock; Werte aus der
# optionalen Datei $1 (KEY<TAB>WERT) ersetzen die Standardwerte.
write_install_conf() {
  local values="${1:-}" tmp
  tmp="$(mktemp)"
  {
    echo "# OxiCloud-Installer: Einstellungen (erzeugt von install-oxicloud.sh ${SCRIPT_VERSION}"
    echo "# am $(date '+%Y-%m-%d %H:%M:%S'))."
    echo "# Diese Datei wird vom Script als root eingelesen - nur root darf sie ändern."
    echo "# Neue Einstellungen späterer Script-Versionen werden automatisch ergänzt."
    echo ""
    config_block_of "${SCRIPT_PATH}" | awk -v vf="${values}" '
      BEGIN { if (vf != "") while ((getline l < vf) > 0) { t = index(l, "\t"); val[substr(l, 1, t - 1)] = substr(l, t + 1) } }
      /^# Ab 1\.28 werden diese Werte/ { skip = 3 }
      skip > 0 { skip--; next }
      match($0, /^[A-Z_][A-Z0-9_]*=/) { k = substr($0, 1, RLENGTH - 1); if (k in val) { print k "=\"" val[k] "\""; next } }
      { print }'
  } > "${tmp}"
  install -m 600 -o root -g root "${tmp}" "${INSTALL_CONF}"
  rm -f "${tmp}"
}

CONF_STATE=""
if [[ -n "${IMPORT_CONFIG_FROM}" ]]; then
  [[ -r "${IMPORT_CONFIG_FROM}" ]] || { echo "Fehler: ${IMPORT_CONFIG_FROM} ist nicht lesbar." >&2; exit 2; }
  [[ -r "${SCRIPT_PATH}" ]] || { echo "Fehler: Das Script muss als Datei aufgerufen werden (nicht per Pipe)." >&2; exit 2; }
  IMPORT_TMP="$(mktemp)"
  import_config_values "${IMPORT_CONFIG_FROM}" > "${IMPORT_TMP}"
  echo "==> Übernehme $(wc -l < "${IMPORT_TMP}") Einstellung(en) aus ${IMPORT_CONFIG_FROM}:"
  cut -f1 "${IMPORT_TMP}" | tr '\n' ' ' | fold -s -w 70 | sed 's/^/      /'; echo ""
  if [[ "${CLI_DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde ${INSTALL_CONF} damit neu schreiben."
  else
    mkdir -p "${CONFIG_DIR}"; chmod 750 "${CONFIG_DIR}"
    if [[ -f "${INSTALL_CONF}" ]]; then
      cp -p "${INSTALL_CONF}" "${INSTALL_CONF}.$(date '+%Y%m%d-%H%M%S').bak"
      echo "    Bisherige ${INSTALL_CONF} gesichert (.bak daneben)."
    fi
    write_install_conf "${IMPORT_TMP}"
    echo "    ${INSTALL_CONF} geschrieben. Bitte kurz prüfen, dann das Script normal starten."
  fi
  rm -f "${IMPORT_TMP}"
  exit 0
fi

if [[ -f "${INSTALL_CONF}" ]]; then
  # Wird als root ausgeführt: nur laden, wenn root gehört und nicht für
  # andere beschreibbar (Datei und Verzeichnis).
  read -r CONF_UID CONF_MODE <<< "$(stat -c '%u %a' "${INSTALL_CONF}")"
  read -r DIR_UID DIR_MODE <<< "$(stat -c '%u %a' "${CONFIG_DIR}")"
  if [[ "${CONF_UID}" != "0" || "${DIR_UID}" != "0" || $(( 8#${CONF_MODE} & 8#022 )) -ne 0 || $(( 8#${DIR_MODE} & 8#002 )) -ne 0 ]]; then
    echo "FEHLER: ${INSTALL_CONF} (oder ${CONFIG_DIR}) gehört nicht root oder ist für andere beschreibbar." >&2
    echo "Aus Sicherheitsgründen wird die Datei nicht geladen. Beheben mit:" >&2
    echo "  chown root:root ${CONFIG_DIR} ${INSTALL_CONF}; chmod 750 ${CONFIG_DIR}; chmod 600 ${INSTALL_CONF}" >&2
    exit 1
  fi
  # shellcheck source=/dev/null
  source "${INSTALL_CONF}"
  CONF_STATE="geladen"
elif [[ -r "${SCRIPT_PATH}" && "${CLI_DRY_RUN}" != "true" ]]; then
  mkdir -p "${CONFIG_DIR}"; chmod 750 "${CONFIG_DIR}"
  write_install_conf ""
  CONF_STATE="neu angelegt"
else
  CONF_STATE="nicht vorhanden (Werte aus dem Script)"
fi
[[ "${CLI_DRY_RUN}" == "true" ]] && DRY_RUN=true

# ---- REVERSE_PROXY_IPS prüfen (1.29) - vor jeder Änderung am System --------
# Nur klare IPv4/IPv6-Adressen bzw. -Netze, weil die Werte in Firewall-Regeln
# und in die .env wandern.
PROXY_V4=""; PROXY_V6=""; PROXY_CIDRS_CSV=""
for proxy_ip in ${REVERSE_PROXY_IPS}; do
  if [[ "${proxy_ip}" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})(/([0-9]|[12][0-9]|3[0-2]))?$ ]] \
     && (( BASH_REMATCH[1] <= 255 && BASH_REMATCH[2] <= 255 && BASH_REMATCH[3] <= 255 && BASH_REMATCH[4] <= 255 )); then
    PROXY_V4="${PROXY_V4:+${PROXY_V4} }${proxy_ip}"
    [[ "${proxy_ip}" == */* ]] || proxy_ip="${proxy_ip}/32"
  elif [[ "${proxy_ip}" =~ ^[0-9A-Fa-f:]*:[0-9A-Fa-f:]*(/([0-9]{1,2}|1[01][0-9]|12[0-8]))?$ ]]; then
    PROXY_V6="${PROXY_V6:+${PROXY_V6} }${proxy_ip}"
    [[ "${proxy_ip}" == */* ]] || proxy_ip="${proxy_ip}/128"
  else
    echo "FEHLER: REVERSE_PROXY_IPS enthält '${proxy_ip}' - erwartet IPv4/IPv6-Adressen oder -Netze, durch Leerzeichen getrennt." >&2
    exit 2
  fi
  PROXY_CIDRS_CSV="${PROXY_CIDRS_CSV:+${PROXY_CIDRS_CSV},}${proxy_ip}"
done
# Wahr, wenn der Proxy auf derselben Maschine läuft (nur Loopback-Adressen).
proxy_ips_are_local() {
  local ip
  for ip in ${REVERSE_PROXY_IPS}; do
    [[ "${ip}" == 127.* || "${ip}" == "::1" || "${ip}" == "::1/128" ]] || return 1
  done
  return 0
}

# ---- Abgeleitete Werte (nicht konfigurierbar) ------------------------------
RELEASES_DIR="${OXICLOUD_HOME}/releases"
CURRENT_LINK="${OXICLOUD_HOME}/current"
CURRENT_GOOD_LINK="${OXICLOUD_HOME}/current-good"
RUSTUP_ENV="${OXICLOUD_HOME}/.cargo/env"
UPDATE_CHECK_CACHE="${CONFIG_DIR}/.update-check-install-oxicloud"
DB_PASS_FILE="${CONFIG_DIR}/.db_password"
BUILD_STATE_FILE="${CONFIG_DIR}/.last_build_ok"
PHASE_TIMES_FILE="${CONFIG_DIR}/.phase-times"
DB_BACKUP_DIR="${BACKUP_DIR}/db"
UNIT_FILE="/etc/systemd/system/oxicloud.service"
LOG_FILE="/var/log/oxicloud-install.log"
SAFE_PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

# ---- Hilfsfunktion: GitHub-Requests optional mit Token authentifizieren ---
github_curl() {
  if [[ -n "${GITHUB_TOKEN}" ]]; then
    curl -H "Authorization: token ${GITHUB_TOKEN}" "$@"
  else
    curl "$@"
  fi
}

# ---- DRY_RUN-Hilfsfunktion: führt einen Befehl nur aus, wenn DRY_RUN=false -
run() {
  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde ausführen: $*"
  else
    "$@"
  fi
}

# ---- Befehle als Dienstbenutzer (neu in 1.28: runuser statt sudo) ----------
# runuser setzt HOME auf das Home des Benutzers (= OXICLOUD_HOME); PATH wird
# auf einen sauberen Standard gesetzt, Rust kommt über RUSTUP_ENV dazu.
as_user() {   # as_user BENUTZER BEFEHL [ARGUMENTE...]
  local user="$1"; shift
  runuser -u "${user}" -- env PATH="${SAFE_PATH}" "$@"
}
# Shell-Befehlsfolge als OXICLOUD_USER im Repository (mit Rust-Umgebung, set -e).
as_oxicloud() {
  runuser -u "${OXICLOUD_USER}" -- env PATH="${SAFE_PATH}" bash -c "
    set -e
    [ -f '${RUSTUP_ENV}' ] && . '${RUSTUP_ENV}'
    cd '${OXICLOUD_HOME}'
    $1
  "
}
# Wie as_oxicloud, zusätzlich mit DATABASE_URL in der Umgebung. Die URL (mit
# Passwort) wird per stdin übergeben und steht so NICHT in der Prozessliste
# (1.27/2). stdin ist danach leer - die Befehle dürfen nicht interaktiv sein.
as_oxicloud_with_db() {
  printf '%s\n' "${DATABASE_URL}" | runuser -u "${OXICLOUD_USER}" -- env PATH="${SAFE_PATH}" bash -c "
    IFS= read -r DATABASE_URL; export DATABASE_URL
    set -e
    [ -f '${RUSTUP_ENV}' ] && . '${RUSTUP_ENV}'
    cd '${OXICLOUD_HOME}'
    $1
  "
}
pg_admin() {  # psql als postgres; SQL per stdin oder Argumente
  runuser -u postgres -- psql -q -v ON_ERROR_STOP=1 "$@"
}

# ---- Fehler-Benachrichtigung + Aufräumarbeiten -----------------------------
ROLLBACK_STATUS=""
# Fix (1.27/11): Eigener Dateiname statt /swapfile, kein fstab-Eintrag.
SWAP_FILE="${OXICLOUD_HOME%/*}/oxicloud-build.swap"
SWAP_AUTO_CREATED=0
SERVICE_STOPPED_BY_US=0
PROGRESS_TICKER_PID=""
PROGRESS_TTY=0
cleanup_on_exit() {
  local exit_code=$?
  trap - ERR

  if [[ -n "${PROGRESS_TICKER_PID}" ]]; then
    kill "${PROGRESS_TICKER_PID}" 2>/dev/null || true
    [[ "${PROGRESS_TTY}" -eq 1 ]] && printf '\r\033[K' >&3 2>/dev/null || true
  fi

  # Fix (1.25/1.27): Unerwartete Abbrüche nicht still, aber auch keine falsche
  # Meldung nach einem bewusst tolerierten Fehler.
  if [[ "${exit_code}" -ne 0 && -n "${LAST_ERR_LINE:-}" && "${LAST_ERR_STATUS:-}" == "${exit_code}" ]]; then
    echo "" >&2
    echo "==> ABBRUCH: unerwarteter Fehler in Zeile ${LAST_ERR_LINE} (Exit-Code ${exit_code})." >&2
    echo "    Befehl: ${LAST_ERR_CMD:-?}" >&2
    echo "    Bitte diese Meldung und das Log (${LOG_FILE}) weitergeben." >&2
  fi

  # Neu (1.28): Hat dieser Lauf den Dienst gestoppt und bricht dann ab, wird
  # versucht, ihn wieder zu starten (mit dem Release, auf das "current" zeigt).
  if [[ "${exit_code}" -ne 0 && "${SERVICE_STOPPED_BY_US}" -eq 1 ]]; then
    echo "==> Abbruch bei gestopptem Dienst: versuche OxiCloud wieder zu starten..." >&2
    if systemctl start oxicloud 2>/dev/null && sleep 3 && systemctl is-active --quiet oxicloud; then
      echo "    Dienst läuft wieder ($(readlink -f "${CURRENT_LINK}" 2>/dev/null))." >&2
    else
      echo "    Dienst startet NICHT. Bitte prüfen: journalctl -u oxicloud -n 50" >&2
      ROLLBACK_STATUS="${ROLLBACK_STATUS} Dienst ist gestoppt!"
    fi
  fi

  # 1.30: Arbeitskopie der .env (enthält das DB-Passwort) nicht liegen lassen.
  [[ -n "${ENV_WORK_TMP:-}" ]] && rm -f "${ENV_WORK_TMP}"

  if [[ "${SWAP_AUTO_CREATED}" -eq 1 ]]; then
    echo "==> Cleanup: entferne vorübergehenden Swap ${SWAP_FILE}..." >&2
    swapoff "${SWAP_FILE}" 2>/dev/null || true
    rm -f "${SWAP_FILE}" 2>/dev/null || true
  fi

  if [[ "${exit_code}" -ne 0 && -n "${NOTIFY_WEBHOOK_URL}" ]]; then
    local host msg payload
    host="$(hostname 2>/dev/null || echo unknown)"
    msg="OxiCloud install/update auf '${host}' fehlgeschlagen (Exit-Code ${exit_code})."
    [[ -n "${ROLLBACK_STATUS}" ]] && msg="${msg} ${ROLLBACK_STATUS}"
    msg="${msg} Log: ${LOG_FILE}"
    payload="$(jq -nc --arg t "${msg}" '{text: $t}' 2>/dev/null)" \
      || payload="$(printf '{"text":"%s"}' "${msg//[\"\\]/}")"
    curl -fsS -m 10 -X POST -H "Content-Type: application/json" \
      --data-binary "${payload}" "${NOTIFY_WEBHOOK_URL}" >/dev/null 2>&1 || true
  fi
  return "${exit_code}"
}
trap cleanup_on_exit EXIT
set -o errtrace
trap 'LAST_ERR_STATUS=$?; LAST_ERR_LINE=${LINENO}; LAST_ERR_CMD=${BASH_COMMAND}' ERR
# Nach einem bewusst tolerierten Fehler aufrufen (siehe cleanup_on_exit).
clear_err() { LAST_ERR_LINE=""; LAST_ERR_STATUS=""; }

if [[ "${DRY_RUN}" == "true" ]]; then
  echo "======================================================================"
  echo " DRY_RUN=true: Es werden KEINE echten Änderungen am System vorgenommen."
  echo " Destruktive/ändernde Schritte werden nur geloggt."
  echo "======================================================================"
fi

# ---- Verhindert parallele Läufe ---------------------------------------------
LOCK_FILE="/var/run/oxicloud-install.lock"
exec 200>"${LOCK_FILE}"
if ! flock -n 200; then
  echo "Fehler: Ein anderer Lauf dieses Scripts ist bereits aktiv (Lock: ${LOCK_FILE})." >&2
  exit 1
fi

# ---- Install-Log (nur für root lesbar, 1.27/1) -------------------------------
mkdir -p "$(dirname "${LOG_FILE}")"
if command -v logrotate &>/dev/null; then
  cat > /etc/logrotate.d/oxicloud-install <<'EOF'
/var/log/oxicloud-install.log {
  weekly
  rotate 8
  compress
  missingok
  notifempty
  copytruncate
  su root root
  create 0600 root root
}
EOF
fi
touch "${LOG_FILE}"
chmod 600 "${LOG_FILE}" "${LOG_FILE}".* 2>/dev/null || true
LOG_HAD_DB_PASSWORD=0
OLD_PW_LOG_RE='^ DB-Passwort: +[0-9a-f]{32}$'
if grep -Eqs "${OLD_PW_LOG_RE}" "${LOG_FILE}" || zgrep -Eqs "${OLD_PW_LOG_RE}" "${LOG_FILE}".* 2>/dev/null; then
  LOG_HAD_DB_PASSWORD=1
fi

# ---- Fortschrittsanzeige (neu in 1.28) --------------------------------------
# Muss VOR der Umleitung in das Log geprüft werden: danach ist stdout eine
# Pipe. Die mitlaufende Zeile geht über fd 3 direkt ans Terminal.
if [[ "${PROGRESS}" == "on" || ( "${PROGRESS}" == "auto" && -t 1 ) ]]; then
  if ( : > /dev/tty ) 2>/dev/null; then
    exec 3>/dev/tty
    PROGRESS_TTY=1
  fi
fi

exec > >(tee -a "${LOG_FILE}") 2>&1
echo ""
echo "===== Install-Lauf gestartet: $(date '+%Y-%m-%d %H:%M:%S') (Script-Version ${SCRIPT_VERSION}) ====="
echo "    Einstellungen: ${INSTALL_CONF} (${CONF_STATE})"
RUN_START="$(date +%s)"

fmt_dur() {  # Sekunden -> m:ss bzw. h:mm:ss
  local s="$1"
  if [[ "${s}" -ge 3600 ]]; then printf '%d:%02d:%02d' $(( s / 3600 )) $(( s % 3600 / 60 )) $(( s % 60 ))
  else printf '%d:%02d' $(( s / 60 )) $(( s % 60 )); fi
}

# Schritte: step "Titel" beendet den vorigen und beginnt den nächsten.
STEP_TOTAL=8
STEP_NO=0
STEP_NAME=""
STEP_START=0
STEP_NOTE=""
STEP_SUMMARY=()
step_done() {
  if [[ -n "${STEP_NAME}" ]]; then
    local d=$(( $(date +%s) - STEP_START ))
    # Auffüllen per ${#...} (zählt Zeichen, nicht Bytes wie printf %-34s - sonst
    # verrutscht die Tabelle bei Umlauten).
    local pad=$(( 30 - ${#STEP_NAME} )); [[ "${pad}" -lt 1 ]] && pad=1
    STEP_SUMMARY+=("$(printf '[%d/%d] %s%*s%8s  %s' "${STEP_NO}" "${STEP_TOTAL}" "${STEP_NAME}" "${pad}" "" "$(fmt_dur "${d}")" "${STEP_NOTE}")")
    [[ "${d}" -ge 20 ]] && echo "    -> ${STEP_NAME}: fertig nach $(fmt_dur "${d}")"
  fi
  STEP_NAME=""
  return 0
}
step() {
  step_done
  STEP_NO=$(( STEP_NO + 1 ))
  STEP_NAME="$1"; STEP_NOTE=""; STEP_START="$(date +%s)"
  echo ""
  echo "[${STEP_NO}/${STEP_TOTAL}] ${STEP_NAME}"
}
step_note() { STEP_NOTE="$1"; }

# Dauer langer Phasen aus dem letzten Lauf (für "dauerte letztes Mal ...").
phase_last() {
  [[ -f "${PHASE_TIMES_FILE}" ]] || return 0
  awk -F= -v k="$1" '$1 == k { v = $2 } END { if (v != "") print v }' "${PHASE_TIMES_FILE}"
}
phase_save() {
  [[ "${DRY_RUN}" == "true" ]] && return 0
  local tmp; tmp="$(mktemp)"
  { grep -v "^$1=" "${PHASE_TIMES_FILE}" 2>/dev/null || true; echo "$1=$2"; } > "${tmp}"
  install -m 600 "${tmp}" "${PHASE_TIMES_FILE}"; rm -f "${tmp}"
}

# Liest die Ausgabe eines langen Befehls zeilenweise: schreibt alles ins Log
# und in die Mitschrift, aktualisiert den Zustand für die Fortschrittszeile.
progress_filter() {  # $1 = Zustandsdatei, $2 = Modus (cargo|plain), $3 = Mitschrift
  trap - ERR
  local state="$1" mode="$2" cap="$3" line n=0 cur=""
  exec 5>>"${LOG_FILE}"
  while IFS= read -r line || [[ -n "${line}" ]]; do
    printf '%s\n' "${line}" >&5
    printf '%s\n' "${line}" >> "${cap}"
    if [[ "${mode}" == "cargo" ]]; then
      if [[ "${line}" =~ ^[[:space:]]*Compiling[[:space:]]+([^[:space:]]+) ]]; then
        n=$(( n + 1 )); cur="${BASH_REMATCH[1]}"
      elif [[ "${line}" =~ ^[[:space:]]*(Finished|Building|Linking) ]]; then
        cur="${BASH_REMATCH[1]}"
      fi
    else
      [[ -n "${line// /}" ]] && cur="${line:0:60}"
    fi
    printf '%s|%s\n' "${n}" "${cur}" > "${state}"
  done
  exec 5>&-
  return 0
}
# Zeichnet jede Sekunde die Fortschrittszeile neu (nur Terminal, fd 3).
progress_ticker() {  # $1 Text, $2 Start, $3 letzte Dauer, $4 Zustand, $5 Modus, $6 Gesamt
  trap - ERR EXIT
  set +e
  local label="$1" start="$2" last="$3" state="$4" mode="$5" total="$6"
  local spin='|/-\' i=0 cols n cur info now line
  cols="$(stty size < /dev/tty 2>/dev/null | awk '{print $2}')"
  [[ "${cols}" =~ ^[0-9]+$ && "${cols}" -ge 40 ]] || cols=100
  while :; do
    IFS='|' read -r n cur < "${state}" 2>/dev/null
    now=$(( $(date +%s) - start ))
    info="$(fmt_dur "${now}")"
    [[ -n "${last}" ]] && info="${info} (letztes Mal $(fmt_dur "${last}"))"
    if [[ "${mode}" == "cargo" ]]; then
      line="  ${spin:i%4:1} ${label}: ${n:-0}/~${total} Crates · ${info} · ${cur}"
    else
      line="  ${spin:i%4:1} ${label}: ${info} · ${cur}"
    fi
    printf '\r\033[K%s' "${line:0:$(( cols - 1 ))}" >&3
    i=$(( i + 1 ))
    sleep 1
  done
}

# run_long PHASE TEXT MODUS -- BEFEHL...: führt einen langen Befehl aus.
# Im Terminal: kompakte Fortschrittszeile, vollständige Ausgabe nur im Log,
# bei Fehler die letzten 40 Zeilen. Sonst: Ausgabe wie gewohnt.
# Die gesamte Ausgabe steht danach in RUN_LONG_OUTPUT (Datei; Aufrufer löscht).
RUN_LONG_OUTPUT=""
run_long() {
  local phase="$1" label="$2" mode="$3"; shift 4
  local last start rc=0 total=0 state
  last="$(phase_last "${phase}")"
  start="$(date +%s)"
  RUN_LONG_OUTPUT="$(mktemp)"
  if [[ -n "${last}" ]]; then
    echo "    ${label} - dauerte letztes Mal ca. $(fmt_dur "${last}") ..."
  else
    echo "    ${label} ..."
  fi
  if [[ "${PROGRESS_TTY}" -eq 1 ]]; then
    [[ "${mode}" == "cargo" && -f "${OXICLOUD_HOME}/Cargo.lock" ]] && total="$(grep -c '^\[\[package\]\]' "${OXICLOUD_HOME}/Cargo.lock" || true)"
    state="$(mktemp)"; echo "0|" > "${state}"
    progress_ticker "${label}" "${start}" "${last}" "${state}" "${mode}" "${total}" &
    PROGRESS_TICKER_PID=$!
    "$@" 2>&1 | progress_filter "${state}" "${mode}" "${RUN_LONG_OUTPUT}" || rc=$?
    kill "${PROGRESS_TICKER_PID}" 2>/dev/null || true
    wait "${PROGRESS_TICKER_PID}" 2>/dev/null || true
    PROGRESS_TICKER_PID=""
    printf '\r\033[K' >&3
    rm -f "${state}"
    if [[ "${rc}" -ne 0 ]]; then
      echo "    --- letzte Zeilen der Ausgabe (vollständig im Log) ---"
      tail -n 40 "${RUN_LONG_OUTPUT}" | sed 's/^/    | /'
    fi
  else
    "$@" 2>&1 | tee "${RUN_LONG_OUTPUT}" || rc=$?
  fi
  clear_err
  local d=$(( $(date +%s) - start ))
  if [[ "${rc}" -eq 0 ]]; then
    phase_save "${phase}" "${d}"
    echo "    ${label}: fertig nach $(fmt_dur "${d}")"
  else
    echo "    ${label}: FEHLGESCHLAGEN nach $(fmt_dur "${d}") (Exit-Code ${rc})" >&2
  fi
  return "${rc}"
}

# ---- Backup-Helfer: legt vor jedem Überschreiben eine Zeitstempel-Kopie an -
# Setzt LAST_BACKUP_PATH auf die angelegte Kopie.
LAST_BACKUP_PATH=""
backup_file() {
  local file="$1"
  if [[ -f "${file}" ]]; then
    local backup_dir base ts backup_path
    backup_dir="$(dirname "${file}")/backups"
    mkdir -p "${backup_dir}"
    ts="$(date '+%Y%m%d-%H%M%S')"
    base="$(basename "${file}")"
    backup_path="${backup_dir}/${base}.${ts}.bak"
    if [[ -e "${backup_path}" ]]; then
      backup_path="${backup_dir}/${base}.${ts}-$$.bak"
    fi
    cp -p "${file}" "${backup_path}"
    LAST_BACKUP_PATH="${backup_path}"
    echo "    Backup angelegt: ${backup_path}"
    prune_newest "${backup_dir}" "${base}.*.bak" "${GENERIC_BACKUP_KEEP}"
  fi
}
# Behält in DIR die KEEP neuesten Dateien zum Muster, löscht ältere.
prune_newest() {  # DIR MUSTER KEEP
  local dir="$1" pattern="$2" keep="$3"
  [[ "${keep}" -gt 0 ]] || return 0
  find "${dir}" -maxdepth 1 -type f -name "${pattern}" -printf '%T@ %p\n' \
    | sort -rn | tail -n +"$(( keep + 1 ))" | cut -d' ' -f2- \
    | while IFS= read -r old; do rm -f "${old}"; done
  return 0
}

# ---- Ressourcen ------------------------------------------------------------
RECOMMENDED_BUILD_CPUS=4
RECOMMENDED_BUILD_RAM_GB=16
RECOMMENDED_BUILD_DISK_GB=20
ACTUAL_CPUS="$(nproc)"
# Fix (1.27/10): gerundet statt abgeschnitten.
ACTUAL_RAM_GB="$(( ($(awk '/MemTotal/{print $2}' /proc/meminfo) + 524288) / 1048576 ))"
ACTUAL_DISK_GB="$(df --output=avail -BG "${OXICLOUD_HOME%/*}" 2>/dev/null | tail -1 | tr -dc '0-9')"
: "${ACTUAL_DISK_GB:=0}"
BUILD_RESOURCES_LOW=0
if [[ "${ACTUAL_CPUS}" -lt "${RECOMMENDED_BUILD_CPUS}" || "${ACTUAL_RAM_GB}" -lt "${RECOMMENDED_BUILD_RAM_GB}" || "${ACTUAL_DISK_GB}" -lt "${RECOMMENDED_BUILD_DISK_GB}" ]]; then
  BUILD_RESOURCES_LOW=1
fi

print_build_resource_banner() {
  echo "    ------------------------------------------------------------------"
  echo "    Ressourcenbedarf zum Kompilieren (Rust LTO + Frontend-Build):"
  echo "      Empfohlen: ${RECOMMENDED_BUILD_CPUS}+ CPU-Kerne, ${RECOMMENDED_BUILD_RAM_GB}+ GB RAM, ~${RECOMMENDED_BUILD_DISK_GB} GB frei"
  echo "      Erkannt:   ${ACTUAL_CPUS} CPU-Kern(e), ca. ${ACTUAL_RAM_GB} GB RAM, ca. ${ACTUAL_DISK_GB} GB frei unter ${OXICLOUD_HOME%/*}"
  echo "    Zu wenig RAM führt typischerweise zu 'signal: 9, SIGKILL' (OOM-Killer)."
  echo "    Hinweis: Mit target-cpu=native läuft die Binary nur auf CPUs mit gleichem"
  echo "    Befehlssatz - nach einem Umzug der VM/des Containers auf einen anderen"
  echo "    CPU-Typ ggf. neu bauen (Absturz mit SIGILL)."
  if [[ "${BUILD_RESOURCES_LOW}" -eq 1 ]]; then
    echo "    ACHTUNG: Die Ressourcen liegen unter der Empfehlung - der Build könnte"
    echo "    fehlschlagen (v.a. bei RAM oder Speicherplatz)."
  fi
  echo "    ------------------------------------------------------------------"
}

###############################################################################
step "Vorbereitung"
###############################################################################
echo "    Ressourcen: ${ACTUAL_CPUS} CPU-Kern(e), ca. ${ACTUAL_RAM_GB} GB RAM, ca. ${ACTUAL_DISK_GB} GB frei unter ${OXICLOUD_HOME%/*}$( [[ ${BUILD_RESOURCES_LOW} -eq 1 ]] && echo " (für einen Neubau knapp)")"

# 1.28: "sudo" wird nicht mehr benötigt (runuser ist Teil von util-linux).
REQUIRED_APT_PACKAGES=(git curl openssl build-essential pkg-config libssl-dev postgresql postgresql-contrib ca-certificates jq)
# Fix (1.24): Ein Paket gilt auch dann als vorhanden, wenn ein installiertes
# Paket es bereitstellt ("Provides"), z. B. postgresql-contrib unter Debian 13.
INSTALLED_PROVIDES="$(dpkg-query -W -f='${Status}|${Package},${Provides}\n' 2>/dev/null \
  | awk -F'|' '$1 == "install ok installed" { print $2 }' \
  | tr ',' '\n' | sed 's/([^)]*)//g; s/[[:space:]]//g; s/:.*$//' | sort -u)"
pkg_present() {
  [[ "$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null)" == "install ok installed" ]] && return 0
  grep -qxF "$1" <<< "${INSTALLED_PROVIDES}"
}
MISSING_PACKAGES=()
for pkg in "${REQUIRED_APT_PACKAGES[@]}"; do
  pkg_present "${pkg}" || MISSING_PACKAGES+=("${pkg}")
done
if [[ ${#MISSING_PACKAGES[@]} -gt 0 ]]; then
  echo "    Fehlende Pakete werden installiert: ${MISSING_PACKAGES[*]}"
  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde ausführen: apt-get update && apt-get install -y ${MISSING_PACKAGES[*]}"
  else
    apt-get update -y
    apt-get install -y "${MISSING_PACKAGES[@]}"
  fi
else
  echo "    Alle benötigten Basis-Pakete sind installiert."
fi
for cmd in git curl jq openssl psql runuser flock; do
  command -v "${cmd}" &>/dev/null || { echo "Fehler: '${cmd}' ist trotz Installationsversuch nicht verfügbar." >&2; exit 1; }
done

mkdir -p "${CONFIG_DIR}"
chmod 750 "${CONFIG_DIR}"
# 1.28: Backups nach BACKUP_DIR (nur root). Alte Ablage einmalig verschieben.
mkdir -p "${DB_BACKUP_DIR}" "${BACKUP_DIR}/pre-clone"
chmod 700 "${BACKUP_DIR}"
for old_pair in "db-backups:${DB_BACKUP_DIR}" "pre-clone-backups:${BACKUP_DIR}/pre-clone"; do
  old_dir="${CONFIG_DIR}/${old_pair%%:*}"; new_dir="${old_pair#*:}"
  if [[ -d "${old_dir}" && "${DRY_RUN}" != "true" ]]; then
    find "${old_dir}" -maxdepth 1 -type f -exec mv -n -t "${new_dir}" {} +
    rmdir "${old_dir}" 2>/dev/null && echo "    Backups aus ${old_dir} nach ${new_dir} verschoben." \
      || echo "    Hinweis: ${old_dir} nicht leer (Namensgleichheit?) - bitte manuell prüfen."
  fi
done

# ---- Selbstprüfung auf neuere Script-Version (rein informativ) ------------
# Fix (1.19): Das Ergebnis dieses Checks stand bisher NUR mitten im
# scrollenden Lauf-Output - im finalen Zusammenfassungsblock am Scriptende
# (der Teil, den man tatsächlich anschaut) tauchte es nicht mehr auf und
# ging damit leicht unter, ohne dass man Grund hätte, extra ins Install-Log
# zu schauen. UPDATE_AVAILABLE_VERSION hält das Ergebnis jetzt über den
# Rest des Laufs hinweg fest, damit der Abschlussblock es erneut anzeigen
# kann. Die Cache-Datei speichert dafür zusätzlich zum Zeitstempel (weiterhin
# erste Zeile, unverändertes Format für Abwärtskompatibilität mit älteren
# Läufen) jetzt optional eine zweite Zeile mit der zuletzt bekannten
# Remote-Version - so lässt sich der Hinweis auch dann noch im
# Abschlussblock anzeigen, wenn der eigentliche GitHub-Abruf in DIESEM Lauf
# wegen UPDATE_CHECK_INTERVAL_HOURS übersprungen wurde, der letzte
# tatsächliche Check (an einem Vortag) aber schon eine neuere Version fand.
UPDATE_AVAILABLE_VERSION=""
# Fix (1.23): Versionen werden jetzt der Größe nach verglichen (sort -V) -
# ein Hinweis kommt nur noch, wenn die Version auf GitHub NEUER ist als die
# lokale. Der Cache merkt sich zusätzlich (Zeile 3) die lokale Version beim
# letzten Check; wurde das Script seither aktualisiert, wird sofort neu
# geprüft statt bis zu UPDATE_CHECK_INTERVAL_HOURS einen veralteten Stand
# anzuzeigen.
version_gt() {  # wahr, wenn $1 > $2
  [[ -n "$1" && -n "$2" && "$1" != "$2" ]] && [[ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" == "$1" ]]
}
if [[ "${CHECK_FOR_UPDATES}" == "true" ]] && command -v curl &>/dev/null; then
  DO_UPDATE_CHECK=1
  CACHED_REMOTE_VERSION=""
  if [[ -f "${UPDATE_CHECK_CACHE}" ]]; then
    LAST_CHECK_EPOCH="$(sed -n '1p' "${UPDATE_CHECK_CACHE}" 2>/dev/null || echo 0)"
    CACHED_REMOTE_VERSION="$(sed -n '2p' "${UPDATE_CHECK_CACHE}" 2>/dev/null || echo "")"
    CACHED_LOCAL_VERSION="$(sed -n '3p' "${UPDATE_CHECK_CACHE}" 2>/dev/null || echo "")"
    [[ "${LAST_CHECK_EPOCH}" =~ ^[0-9]+$ ]] || LAST_CHECK_EPOCH=0
    NOW_EPOCH="$(date +%s)"
    AGE_HOURS=$(( (NOW_EPOCH - LAST_CHECK_EPOCH) / 3600 ))
    [[ "${AGE_HOURS}" -lt "${UPDATE_CHECK_INTERVAL_HOURS}" && "${CACHED_LOCAL_VERSION}" == "${SCRIPT_VERSION}" ]] && DO_UPDATE_CHECK=0
  fi

  if [[ "${DO_UPDATE_CHECK}" -eq 1 ]]; then
    REMOTE_SCRIPT_VERSION=""
    REMOTE_RAW_SCRIPT="$(github_curl -fsS -m 5 \
      "https://raw.githubusercontent.com/${UPDATE_CHECK_REPO}/${UPDATE_CHECK_BRANCH}/install-oxicloud.sh" 2>/dev/null)" || true
    if [[ -n "${REMOTE_RAW_SCRIPT}" ]]; then
      # Fix (1.25): Here-String statt "printf | grep -m1": grep -m1 beendet
      # sich nach dem ersten Treffer, printf bekam bei Scripts über 64 KB
      # (Pipe-Puffer) ein SIGPIPE, und mit "set -o pipefail" brach das ganze
      # Script an dieser Stelle KOMMENTARLOS ab.
      REMOTE_SCRIPT_VERSION="$(grep -m1 '^SCRIPT_VERSION=' <<< "${REMOTE_RAW_SCRIPT}" | cut -d'"' -f2 || true)"
      if version_gt "${REMOTE_SCRIPT_VERSION}" "${SCRIPT_VERSION}"; then
        UPDATE_AVAILABLE_VERSION="${REMOTE_SCRIPT_VERSION}"
        echo ""
        echo "Hinweis: Auf GitHub liegt eine neuere Version von install-oxicloud.sh"
        echo "         (lokal: ${SCRIPT_VERSION}, dort auf '${UPDATE_CHECK_BRANCH}': ${REMOTE_SCRIPT_VERSION})."
        echo "         https://github.com/${UPDATE_CHECK_REPO}"
        echo "         (Dieser Hinweis erscheint am Ende auch nochmal in der Zusammenfassung.)"
        echo ""
      elif version_gt "${SCRIPT_VERSION}" "${REMOTE_SCRIPT_VERSION}"; then
        echo "    Info: Lokale Script-Version ${SCRIPT_VERSION} ist neuer als die auf GitHub (${REMOTE_SCRIPT_VERSION})."
        echo "    (Noch nicht hochgeladen? GitHub liefert neue Dateien manchmal erst nach einigen Minuten aus.)"
      fi
    fi
    mkdir -p "$(dirname "${UPDATE_CHECK_CACHE}")" 2>/dev/null || true
    { date +%s; echo "${REMOTE_SCRIPT_VERSION}"; echo "${SCRIPT_VERSION}"; } > "${UPDATE_CHECK_CACHE}" 2>/dev/null || true
  elif version_gt "${CACHED_REMOTE_VERSION}" "${SCRIPT_VERSION}"; then
    # Check heute schon gelaufen (Cache greift), der letzte tatsächliche
    # Check hatte aber eine neuere Version gefunden - Hinweis bleibt sichtbar.
    UPDATE_AVAILABLE_VERSION="${CACHED_REMOTE_VERSION}"
  fi
fi


###############################################################################
step "Quellcode"
###############################################################################
if [[ "${DRY_RUN}" == "true" ]]; then
  id -u "${OXICLOUD_USER}" &>/dev/null || echo "    [DRY_RUN] würde Systembenutzer '${OXICLOUD_USER}' anlegen."
else
  id -u "${OXICLOUD_USER}" &>/dev/null || useradd -r -M -d "${OXICLOUD_HOME}" -s /usr/sbin/nologin "${OXICLOUD_USER}"
fi

mkdir -p "${OXICLOUD_HOME}"
# 1.28: Verzeichnisse, in die nur der Dienstbenutzer selbst schreibt (Build-
# Ausgabe, Toolchain), werden übersprungen - sonst wird bei jedem Lauf der
# komplette target/-Baum durchsucht.
WRONG_OWNED="$(find "${OXICLOUD_HOME}" \
  \( -path "${OXICLOUD_HOME}/target" -o -path "${OXICLOUD_HOME}/frontend/node_modules" \
     -o -path "${OXICLOUD_HOME}/.cargo" -o -path "${OXICLOUD_HOME}/.rustup" \) -prune \
  -o \( ! -user "${OXICLOUD_USER}" -o ! -group "${OXICLOUD_USER}" \) -print -quit 2>/dev/null || true)"
if [[ -n "${WRONG_OWNED}" ]]; then
  echo "    ${OXICLOUD_HOME} enthält falsch gehörende Dateien (z. B. ${WRONG_OWNED}), korrigiere..."
  run chown -R "${OXICLOUD_USER}:${OXICLOUD_USER}" "${OXICLOUD_HOME}"
fi

resolve_target_ref() {
  if [[ -z "${OXICLOUD_VERSION_PIN}" ]]; then
    echo "main"
  elif [[ "${OXICLOUD_VERSION_PIN}" == "latest" ]]; then
    local tag
    tag="$(github_curl -fsSL https://api.github.com/repos/AtalayaLabs/OxiCloud/releases/latest 2>/dev/null | jq -r '.tag_name // empty' 2>/dev/null)" || true
    if [[ -z "${tag}" ]]; then
      echo "Fehler: Konnte neuestes GitHub-Release nicht ermitteln (API nicht erreichbar, Rate-Limit erreicht oder keine Releases vorhanden)." >&2
      echo "Tipp: GITHUB_TOKEN in ${INSTALL_CONF} setzen, falls das Rate-Limit die Ursache ist." >&2
      return 1
    fi
    echo "${tag}"
  else
    echo "${OXICLOUD_VERSION_PIN}"
  fi
}
TARGET_REF="$(resolve_target_ref)" || exit 1
if [[ "${OXICLOUD_VERSION_PIN}" == "latest" ]]; then
  echo "    OXICLOUD_VERSION_PIN=latest -> aktuell aufgelöst zu Release: ${TARGET_REF}"
elif [[ -n "${OXICLOUD_VERSION_PIN}" ]]; then
  echo "    OXICLOUD_VERSION_PIN gesetzt auf festen Tag: ${TARGET_REF}"
else
  echo "    Kein Pin gesetzt, folge dem main-Branch (Entwicklungsversion)."
fi

git_oxi() { as_user "${OXICLOUD_USER}" git -C "${OXICLOUD_HOME}" "$@"; }

if [[ ! -d "${OXICLOUD_HOME}/.git" ]]; then
  if [[ -n "$(ls -A "${OXICLOUD_HOME}" 2>/dev/null)" ]]; then
    echo "    Verzeichnis ${OXICLOUD_HOME} ist nicht leer, aber noch kein Git-Repo."
    PRE_CLONE_BACKUP_FILE="${BACKUP_DIR}/pre-clone/oxicloud-home-$(date '+%Y%m%d-%H%M%S').tar.gz"
    echo "    Sichere bestehenden Inhalt vorsichtshalber unter: ${PRE_CLONE_BACKUP_FILE}"
    if [[ "${DRY_RUN}" == "true" ]]; then
      echo "    [DRY_RUN] würde Tarball anlegen und danach ${OXICLOUD_HOME} leeren."
    else
      # Fix (1.27/12): Ohne Backup wird nichts gelöscht.
      if ! tar -czf "${PRE_CLONE_BACKUP_FILE}" -C "$(dirname "${OXICLOUD_HOME}")" "$(basename "${OXICLOUD_HOME}")"; then
        rm -f "${PRE_CLONE_BACKUP_FILE}"
        echo "FEHLER: Tarball-Backup von ${OXICLOUD_HOME} ist fehlgeschlagen - lösche nichts und breche ab." >&2
        exit 1
      fi
      chmod 600 "${PRE_CLONE_BACKUP_FILE}"
      find "${OXICLOUD_HOME}" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
    fi
  fi
  OLD_REV="none"
  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde 'git clone ${REPO_URL} ${OXICLOUD_HOME}' ausführen."
  else
    as_user "${OXICLOUD_USER}" git clone -q "${REPO_URL}" "${OXICLOUD_HOME}"
  fi
else
  OLD_REV="$(git_oxi rev-parse HEAD)"
  run git_oxi fetch -q --tags --force origin
  if [[ -n "$(git_oxi status --porcelain --untracked-files=no)" ]]; then
    echo "    WARNUNG: Lokale, nicht committete Änderungen an getrackten Dateien gefunden."
    echo "    ${OXICLOUD_HOME} wird ausschließlich vom Script verwaltet - sichere die"
    echo "    Änderungen als Patch und verwerfe sie."
    if [[ "${DRY_RUN}" == "true" ]]; then
      echo "    [DRY_RUN] würde Patch sichern und 'git reset --hard HEAD' ausführen."
    else
      PATCH_DIR="${OXICLOUD_HOME}/local-changes-backup"
      mkdir -p "${PATCH_DIR}"
      chown "${OXICLOUD_USER}:${OXICLOUD_USER}" "${PATCH_DIR}"
      PATCH_FILE="${PATCH_DIR}/discarded-$(date '+%Y%m%d-%H%M%S').patch"
      git_oxi diff > "${PATCH_FILE}"
      echo "    Patch gesichert unter: ${PATCH_FILE}"
      git_oxi reset -q --hard HEAD
    fi
  fi
fi

if [[ "${DRY_RUN}" != "true" ]]; then
  if [[ "${TARGET_REF}" == "main" ]]; then
    git_oxi checkout -q main
    git_oxi fetch -q origin main
    git_oxi reset -q --hard origin/main
  else
    git_oxi checkout -q "${TARGET_REF}" \
      || { echo "Fehler: Tag/Referenz '${TARGET_REF}' existiert nicht im Repository." >&2; exit 1; }
  fi
  NEW_REV="$(git_oxi rev-parse HEAD)"
else
  NEW_REV="${OLD_REV}"
fi
if [[ "${OLD_REV}" != "${NEW_REV}" ]]; then
  echo "    Neuer Stand: ${OLD_REV:0:8} -> ${NEW_REV:0:8}"
  step_note "${OLD_REV:0:8} -> ${NEW_REV:0:8}"
else
  echo "    Keine neuen Commits (${NEW_REV:0:8})."
  step_note "unverändert (${NEW_REV:0:8})"
fi

# ---- Muss gebaut werden? (1.28: Release-Verzeichnisse) ---------------------
BUILD_FEATURES=""
if [[ "${ENABLE_PLUGINS}" == "true" ]]; then
  BUILD_FEATURES="--features plugins"
fi
# Schlüssel des Builds: Commit, Features und (falls gepinnt) Rust-Version.
BUILD_KEY="${NEW_REV}|${BUILD_FEATURES}|${RUST_VERSION_PIN}"
release_valid() { [[ -n "$1" && -x "$1/oxicloud" && -d "$1/static-dist" ]]; }

NEED_BUILD=0
ADOPT_LEGACY=0
TARGET_RELEASE=""
STATE_LINE="$(cat "${BUILD_STATE_FILE}" 2>/dev/null || true)"
if [[ "${STATE_LINE}" == *$'\t'* ]]; then
  STATE_KEY="${STATE_LINE%%$'\t'*}"
  STATE_DIR="${STATE_LINE#*$'\t'}"
else
  STATE_KEY=""; STATE_DIR=""
fi
if [[ "${STATE_KEY}" == "${BUILD_KEY}" ]] && release_valid "${STATE_DIR}"; then
  TARGET_RELEASE="${STATE_DIR}"
  echo "    Fertiger Build für diesen Stand vorhanden: ${TARGET_RELEASE}"
elif [[ "${STATE_LINE}" == "${NEW_REV}|${BUILD_FEATURES}" && -z "${RUST_VERSION_PIN}" \
        && -x "${OXICLOUD_HOME}/target/release/oxicloud" && -d "${OXICLOUD_HOME}/static-dist" ]]; then
  # Erster Lauf mit 1.28: vorhandener Build (altes Format) passt zum Commit.
  ADOPT_LEGACY=1
  echo "    Vorhandener Build passt zum Stand - wird ohne Neukompilieren ins neue Release-Format übernommen."
else
  NEED_BUILD=1
  echo "    Kein passender Build vorhanden -> Neubau erforderlich."
fi

###############################################################################
step "Werkzeuge"
###############################################################################
if ! as_oxicloud 'command -v cargo' &>/dev/null; then
  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde rustup installieren."
  else
    echo "    Installiere Rust (rustup)..."
    as_oxicloud 'curl --proto "=https" --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y -q --no-modify-path'
  fi
fi

OLD_RUST_VERSION="$(as_oxicloud 'cargo --version' 2>/dev/null || echo "none")"
NEW_RUST_VERSION="${OLD_RUST_VERSION}"
if [[ "${NEED_BUILD}" -eq 1 || "${REBUILD_ON_TOOLCHAIN_UPDATE}" == "true" ]]; then
  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] Rust-Update übersprungen."
  elif [[ -n "${RUST_VERSION_PIN}" ]]; then
    echo "    Rust-Version ist festgenagelt auf ${RUST_VERSION_PIN}"
    as_oxicloud "rustup -q toolchain install ${RUST_VERSION_PIN} && rustup -q default ${RUST_VERSION_PIN}"
  else
    echo "    Prüfe auf Rust-Updates (rustup update stable)..."
    as_oxicloud 'rustup -q update stable && rustup -q default stable'
  fi
  [[ "${DRY_RUN}" == "true" ]] || NEW_RUST_VERSION="$(as_oxicloud 'cargo --version')"
  if [[ "${DRY_RUN}" == "true" ]]; then
    :
  elif [[ "${OLD_RUST_VERSION}" != "${NEW_RUST_VERSION}" ]]; then
    echo "    Rust aktualisiert: ${OLD_RUST_VERSION} -> ${NEW_RUST_VERSION}"
    if [[ "${REBUILD_ON_TOOLCHAIN_UPDATE}" == "true" && "${NEED_BUILD}" -eq 0 ]]; then
      echo "    REBUILD_ON_TOOLCHAIN_UPDATE=true -> Neubau mit der neuen Toolchain."
      NEED_BUILD=1; ADOPT_LEGACY=0; TARGET_RELEASE=""
    fi
  else
    echo "    Rust ist aktuell: ${NEW_RUST_VERSION}"
  fi
else
  echo "    Rust: ${OLD_RUST_VERSION} (Update erst beim nächsten Build)"
fi

if ! as_oxicloud 'command -v sqlx' &>/dev/null; then
  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde sqlx-cli installieren."
  else
    run_long sqlx-cli "sqlx-cli installieren" plain -- \
      as_oxicloud 'cargo install --locked sqlx-cli --no-default-features --features rustls,postgres'
    rm -f "${RUN_LONG_OUTPUT}"
  fi
fi

# Fix (1.27/5): NodeSource-Repository direkt einrichten statt "curl | bash".
setup_nodesource_repo() {
  local major="$1" keyring="/etc/apt/keyrings/nodesource.asc" tmpkey
  mkdir -p /etc/apt/keyrings
  tmpkey="$(mktemp)"
  if ! curl -fsSL -m 30 https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key -o "${tmpkey}" \
     || ! grep -q -- '-----BEGIN PGP PUBLIC KEY BLOCK-----' "${tmpkey}"; then
    rm -f "${tmpkey}"
    echo "Fehler: NodeSource-Signaturschlüssel konnte nicht geladen werden." >&2
    exit 1
  fi
  install -m 644 "${tmpkey}" "${keyring}"
  rm -f "${tmpkey}"
  rm -f /etc/apt/sources.list.d/nodesource.sources
  echo "deb [signed-by=${keyring}] https://deb.nodesource.com/node_${major}.x nodistro main" \
    > /etc/apt/sources.list.d/nodesource.list
  cat > /etc/apt/preferences.d/nodejs <<'EOF'
Package: nodejs
Pin: origin deb.nodesource.com
Pin-Priority: 600
EOF
}

# 1.28: Node.js wird nur für den Frontend-Build gebraucht.
LATEST_LTS_MAJOR=""
if [[ "${NEED_BUILD}" -eq 1 ]]; then
  if [[ -n "${NODE_VERSION_PIN}" ]]; then
    LATEST_LTS_MAJOR="${NODE_VERSION_PIN}"
  else
    LATEST_LTS_MAJOR="$(curl -fsSL -m 20 https://nodejs.org/dist/index.json 2>/dev/null | jq -r '[.[] | select(.lts != false)][0].version' 2>/dev/null | sed 's/^v//' | cut -d. -f1)" || true
    if [[ -z "${LATEST_LTS_MAJOR}" ]]; then
      echo "    Konnte aktuelle Node.js-Version nicht ermitteln, falle zurück auf Node 24." >&2
      LATEST_LTS_MAJOR=24
    fi
  fi
  CURRENT_NODE_MAJOR="0"
  command -v node &>/dev/null && CURRENT_NODE_MAJOR="$(node -v | sed 's/v//;s/\..*//')"
  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde Node.js ${LATEST_LTS_MAJOR}.x installieren/aktualisieren."
  elif [[ "${CURRENT_NODE_MAJOR}" -ne "${LATEST_LTS_MAJOR}" ]]; then
    echo "    Installiere Node.js ${LATEST_LTS_MAJOR}.x (bisher: ${CURRENT_NODE_MAJOR})..."
    setup_nodesource_repo "${LATEST_LTS_MAJOR}"
    apt-get update -qq
    apt-get install -y -qq nodejs
  else
    echo "    Node.js ${CURRENT_NODE_MAJOR}.x: prüfe auf Patch-Updates..."
    apt-get update -qq
    apt-get install -y -qq --only-upgrade nodejs
  fi
  if [[ "${DRY_RUN}" != "true" ]]; then
    command -v node &>/dev/null || { echo "Fehler: 'node' ist nicht verfügbar." >&2; exit 1; }
    command -v npm  &>/dev/null || { echo "Fehler: 'npm' ist nicht verfügbar." >&2; exit 1; }
    echo "    Node.js $(node -v), npm $(npm -v)"
  fi
else
  echo "    Node.js: nicht benötigt (kein Build)."
  step_note "nur geprüft"
fi
if [[ "${DRY_RUN}" != "true" ]]; then
  as_oxicloud 'command -v cargo && command -v sqlx' &>/dev/null \
    || { echo "Fehler: cargo/sqlx sind für Benutzer ${OXICLOUD_USER} nicht verfügbar." >&2; exit 1; }
fi

###############################################################################
step "Datenbank"
###############################################################################
run systemctl enable --now -q postgresql

if [[ -f "${DB_PASS_FILE}" ]]; then
  DB_PASS="$(cat "${DB_PASS_FILE}")"
  DB_PASS_IS_NEW=0
else
  DB_PASS="$(openssl rand -hex 16)"
  DB_PASS_IS_NEW=1
  echo "    Neues DB-Passwort erzeugt (wird in ${DB_PASS_FILE} gespeichert)."
fi

if [[ "${DRY_RUN}" == "true" ]]; then
  echo "    [DRY_RUN] würde Rolle/Datenbank '${DB_USER}'/'${DB_NAME}' anlegen (falls nötig) und Passwort setzen."
else
  # Fix (1.27/2): SQL mit Passwort per stdin, nicht per "-c" (Prozessliste).
  if [[ "$(runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='${DB_USER}'")" != "1" ]]; then
    pg_admin <<< "CREATE ROLE ${DB_USER} WITH LOGIN PASSWORD '${DB_PASS}';"
    echo "    Rolle '${DB_USER}' angelegt."
  fi
  if [[ "$(runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'")" != "1" ]]; then
    pg_admin -c "CREATE DATABASE ${DB_NAME} OWNER ${DB_USER};"
    echo "    Datenbank '${DB_NAME}' angelegt."
  fi
  pg_admin >/dev/null <<< "ALTER ROLE ${DB_USER} WITH PASSWORD '${DB_PASS}';"
fi
if [[ "${DB_PASS_IS_NEW}" -eq 1 && "${DRY_RUN}" != "true" ]]; then
  ( umask 077; printf '%s' "${DB_PASS}" > "${DB_PASS_FILE}" )
fi

DATABASE_URL="postgres://${DB_USER}:${DB_PASS}@localhost:5432/${DB_NAME}"

if [[ "${DRY_RUN}" != "true" ]]; then
  if ! PGPASSWORD="${DB_PASS}" psql -h localhost -U "${DB_USER}" -d "${DB_NAME}" -c "SELECT 1;" >/dev/null 2>&1; then
    echo "FEHLER: Verbindung zur Datenbank '${DB_NAME}' als '${DB_USER}' schlägt fehl," >&2
    echo "obwohl Rolle/Datenbank/Passwort gerade eben gesetzt wurden." >&2
    echo "Mögliche Ursache: pg_hba.conf erlaubt kein Passwort-Login für 'localhost'" >&2
    echo "(z.B. 'peer' statt 'scram-sha-256'). Prüfen: grep -v '^#' /etc/postgresql/*/main/pg_hba.conf" >&2
    exit 1
  fi
  echo "    Rolle, Datenbank und Verbindung in Ordnung."
fi

###############################################################################
step "Konfiguration"
###############################################################################
mkdir -p "${STORAGE_DIR}"
# 1.28: Nur korrigieren, wenn wirklich etwas falsch gehört. "chown -R" lief
# bisher bei jedem Lauf über alle Nutzerdateien.
WRONG_OWNED_STORAGE="$(find "${STORAGE_DIR}" \( ! -user "${OXICLOUD_USER}" -o ! -group "${OXICLOUD_USER}" \) -print -quit 2>/dev/null || true)"
if [[ -n "${WRONG_OWNED_STORAGE}" ]]; then
  echo "    Storage enthält falsch gehörende Dateien (z. B. ${WRONG_OWNED_STORAGE}), korrigiere..."
  run chown -R "${OXICLOUD_USER}:${OXICLOUD_USER}" "${STORAGE_DIR}"
fi
# Fix (1.30): per findmnt statt fest eingebautem /mnt.
STORAGE_FS="$(findmnt -n -o TARGET -T "${STORAGE_DIR}" 2>/dev/null || true)"
if [[ -n "${STORAGE_FS}" && "${STORAGE_FS}" == "$(findmnt -n -o TARGET -T / 2>/dev/null || echo /)" ]]; then
  echo "    Hinweis: ${STORAGE_DIR} liegt auf keiner eigenen Platte/Partition (gleiches Dateisystem wie /)."
fi

# .env-Abgleich mit der Vorlage (1.21) und Sprachwahl (1.22).
# - Die Vorlage aus dem Repository wird unter example.env, .env.example und
#   env.example gesucht. Fehlt sie, bricht das Script nicht ab.
# - Jede Variable der Vorlage, die in der .env weder aktiv noch auskommentiert
#   vorkommt, wird samt Erklärungstext ergänzt (aktiv bleibt aktiv, auch mit
#   leerem Wert; auskommentiert bleibt auskommentiert). Vorhandene Werte werden
#   nie verändert.
# - ENV_LANGUAGE (siehe Konfigurationsblock) wählt die Sprache der Erklärungen.
#   Ist sie gesetzt, wird die .env einmalig auf die Vorlage der gewählten
#   Sprache umgebaut; danach wird nur noch ergänzt. Eine Markierungszeile in
#   der .env merkt sich die Sprache.
# Alle Parser sind POSIX-awk (laufen auch mit mawk).
ENV_LANG_MARK="# install-oxicloud.sh: env-language="

find_env_template() {
  local f
  for f in example.env .env.example env.example; do
    if [[ -f "${OXICLOUD_HOME}/${f}" ]]; then
      printf '%s\n' "${OXICLOUD_HOME}/${f}"
      return 0
    fi
  done
  return 1
}

# Gemeinsamer awk-Baustein: Variablenname einer Zeile (aktiv oder #auskommentiert).
ENV_AWK_VARNAME='
  function varname(line,   t, c) {
    t = line
    sub(/\r$/, "", t)
    c = (t ~ /^[ \t]*#/)
    sub(/^[ \t]*#?[ \t]*(export[ \t]+)?/, "", t)
    # aktive Zeilen: jeder gültige Name; auskommentierte: nur GROSS (sonst Prosa)
    if (c ? (t ~ /^[A-Z_][A-Z0-9_]*=/) : (t ~ /^[A-Za-z_][A-Za-z0-9_]*=/)) return substr(t, 1, index(t, "=") - 1)
    return ""
  }
  function isactive(line) { return line !~ /^[ \t]*#/ }
'

# Alle Variablennamen einer Datei (je Zeile einer).
env_keys() {
  awk "${ENV_AWK_VARNAME}"'{ k = varname($0); if (k != "") print k }' "$1" | sort -u
}

# env_missing_blocks VORLAGE ENV AUSGABE STATISTIK [ERLAUBT] [HINWEIS]
# Schreibt nach AUSGABE alle Blöcke (Erklärung + Variablenzeile) aus VORLAGE,
# deren Variable in ENV nicht vorkommt; optional nur Variablen aus der Datei
# ERLAUBT (ein Name pro Zeile) und mit einer HINWEIS-Zeile vor jedem Block.
# STATISTIK: Zeile 1 "aktiv auskommentiert", Zeile 2 die Namen.
env_missing_blocks() {
  awk -v outfile="$3" -v statfile="$4" -v allowfile="${5:-}" -v note="${6:-}" "${ENV_AWK_VARNAME}"'
    BEGIN { if (allowfile != "") { useallow = 1; while ((getline a < allowfile) > 0) allow[a] = 1 } }
    FILENAME == ARGV[1] { k = varname($0); if (k != "") have[k] = 1; next }
    {
      line = $0; sub(/\r$/, "", line)
      if (line ~ /^[ \t]*$/) { cbuf = ""; afterVar = 0; next }
      k = varname(line)
      if (k == "") {
        if (afterVar) { cbuf = ""; afterVar = 0 }
        cbuf = cbuf line "\n"
        next
      }
      afterVar = 1
      if ((k in have) || (k in done) || (useallow && !(k in allow))) next
      done[k] = 1
      printf "\n%s%s%s\n", (note != "" ? note "\n" : ""), cbuf, line > outfile
      cbuf = ""
      if (isactive(line)) na++; else nc++
      names = names " " k
    }
    END { printf "%d %d\n%s\n", na + 0, nc + 0, names > statfile }
  ' "$2" "$1"
}

# Wirksame Einstellungen einer .env wie systemd sie liest (letzte aktive Zeile
# je Variable gewinnt), sortiert - zum Vergleich vor/nach einem Umbau.
env_effective() {
  awk "${ENV_AWK_VARNAME}"'
    { line = $0; sub(/\r$/, "", line); k = varname(line)
      if (k != "" && isactive(line)) { v = line; sub(/^[ \t]*(export[ \t]+)?/, "", v); val[k] = v } }
    END { for (k in val) print val[k] }
  ' "$1" | sort
}

# env_rebuild VORLAGE ALTE_ENV REPO_SCHLÜSSEL NEUE_ENV
# Baut die .env im Aufbau der VORLAGE neu: Für jede Variable wird die eigene
# Zeile aus ALTE_ENV eingesetzt (aktiv, sonst auskommentiert), alles andere
# kommt aus der Vorlage. Blöcke der Vorlage, deren Variable es im Repository
# nicht (mehr) gibt und die in ALTE_ENV nicht vorkommt, entfallen. Variablen
# aus ALTE_ENV, die die Vorlage nicht kennt, kommen ans Ende.
env_rebuild() {
  awk -v repofile="$3" -v otherhdr="$5" "${ENV_AWK_VARNAME}"'
    BEGIN { while ((getline a < repofile) > 0) repo[a] = 1 }
    FILENAME == ARGV[1] {
      line = $0; sub(/\r$/, "", line); k = varname(line)
      if (k == "") next
      if (!(k in seen)) { seen[k] = 1; order[++n] = k }
      if (isactive(line)) act[k] = line
      else if (!(k in com)) com[k] = line
      next
    }
    function flush() { printf "%s", cbuf; cbuf = "" }
    {
      line = $0; sub(/\r$/, "", line)
      if (line ~ /^[ \t]*$/) { flush(); print ""; next }
      k = varname(line)
      if (k == "") { cbuf = cbuf line "\n"; next }
      if (!(k in repo) && !(k in act) && !(k in com)) { cbuf = ""; next }
      flush()
      if (!(k in placed)) {
        placed[k] = 1
        if (k in act) { print act[k]; next }
        if (k in com) { print com[k]; next }
        print line; next
      }
      # weitere Zeile derselben Variable in der Vorlage: nie zusätzlich aktiv
      if (isactive(line)) print "#" line; else print line
    }
    END {
      flush()
      first = 1
      for (i = 1; i <= n; i++) {
        k = order[i]
        if (k in placed) continue
        if (first) { printf "\n%s\n", otherhdr; first = 0 }
        if (k in act) print act[k]; else print com[k]
      }
    }
  ' "$2" "$1" > "$4"
}

# Vorlage für die gewählte Sprache (leer, wenn nicht vorhanden).
env_lang_template() {
  local lang="$1" repo_tpl="$2"
  case "${lang}" in
    "") return 0 ;;
    en) printf '%s\n' "${repo_tpl}" ;;
    *)  [[ -f "${ENV_TEMPLATE_DIR}/example.env.${lang}" ]] && printf '%s\n' "${ENV_TEMPLATE_DIR}/example.env.${lang}" ;;
  esac
  return 0
}

# Texte für die Überschriften der ergänzten Teile.
env_texts() {
  if [[ "${ENV_LANGUAGE}" == "de" || -z "${ENV_LANGUAGE}" ]]; then
    ENV_TXT_ADDED="Automatisch ergänzt aus"
    ENV_TXT_OPTIONAL="# Auskommentierte Zeilen (#VARIABLE=...) sind optional und ohne Wirkung.
# Zum Aktivieren das # entfernen und den Wert anpassen."
    ENV_TXT_UNTRANSLATED="# [noch nicht übersetzt - Text aus der englischen Vorlage des Repositorys]"
    ENV_TXT_OTHER="# --- Weitere Einstellungen aus der bisherigen .env (nicht in der Vorlage) ---"
  else
    ENV_TXT_ADDED="Automatically added from"
    ENV_TXT_OPTIONAL="# Commented lines (#VARIABLE=...) are optional and have no effect.
# Remove the # and adjust the value to enable them."
    ENV_TXT_UNTRANSLATED="# [not translated yet - text from the repository template]"
    ENV_TXT_OTHER="# --- Further settings from the previous .env (not in the template) ---"
  fi
}

# Fehlende Variablen an die .env anhängen. $1 = Vorlage mit den Texten,
# $2 = Repository-Vorlage (maßgeblich dafür, welche Variablen es gibt).
env_append_missing() {
  local text_tpl="$1" repo_tpl="$2" env="${CONFIG_DIR}/.env"
  local add stat add2 stat2 keys na=0 nc=0 na2=0 nc2=0 names names2
  add="$(mktemp)"; stat="$(mktemp)"; add2="$(mktemp)"; stat2="$(mktemp)"; keys="$(mktemp)"
  env_keys "${repo_tpl}" > "${keys}"
  : > "${add}"; : > "${add2}"
  env_missing_blocks "${text_tpl}" "${env}" "${add}" "${stat}" "${keys}"
  read -r na nc < "${stat}"; names="$(sed -n '2p' "${stat}")"
  if [[ "${text_tpl}" != "${repo_tpl}" ]]; then
    # was die Übersetzung (noch) nicht kennt, kommt aus der Repository-Vorlage
    local tmpenv; tmpenv="$(mktemp)"
    cat "${env}" "${add}" > "${tmpenv}"
    env_missing_blocks "${repo_tpl}" "${tmpenv}" "${add2}" "${stat2}" "" "${ENV_TXT_UNTRANSLATED}"
    read -r na2 nc2 < "${stat2}"; names2="$(sed -n '2p' "${stat2}")"
    rm -f "${tmpenv}"
  fi
  local total=$(( na + nc + na2 + nc2 ))
  ENV_ADDED_TOTAL=${total}; ENV_ADDED_UNTRANSLATED=$(( na2 + nc2 ))
  if [[ ${total} -eq 0 ]]; then
    echo "    .env ist vollständig: alle Variablen der Vorlage sind vorhanden (aktiv oder auskommentiert)."
  elif [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde ${total} Variable(n) ergänzen ($(( na + na2 )) aktiv, $(( nc + nc2 )) auskommentiert), z. B.:$(printf '%s\n' ${names} ${names2:-} | head -n 12 | tr '\n' ' ' | sed 's/^/ /')…"
  else
    backup_file "${env}"
    {
      echo ""
      echo "# ============================================================================="
      local src; src="$(basename "${text_tpl}")"
      [[ -s "${add2}" ]] && src="${src} / $(basename "${repo_tpl}")"
      echo "# ${ENV_TXT_ADDED} ${src} $(date '+%Y-%m-%d %H:%M:%S')"
      echo "${ENV_TXT_OPTIONAL}"
      echo "# ============================================================================="
      cat "${add}" "${add2}"
    } >> "${env}"
    echo "    Ergänzt: ${total} Variable(n), davon $(( na + na2 )) aktiv und $(( nc + nc2 )) auskommentiert (optional)."
    [[ $(( nc2 + na2 )) -gt 0 ]] && echo "    Davon noch nicht übersetzt (Text englisch): $(( na2 + nc2 )) -${names2}"
    [[ $(( na + na2 )) -gt 0 ]] && echo "    Aktiv ergänzt:$(cat "${add}" "${add2}" | grep -v '^[[:space:]]*#' | grep -o '^[A-Z_][A-Z0-9_]*' | tr '\n' ' ' | sed 's/^/ /')"
  fi
  rm -f "${add}" "${stat}" "${add2}" "${stat2}" "${keys}"
}

# .env auf die Vorlage der gewählten Sprache umbauen (mit Prüfung).
env_convert_language() {
  local lang_tpl="$1" repo_tpl="$2" env="${CONFIG_DIR}/.env"
  local keys new before after
  keys="$(mktemp)"; new="$(mktemp)"; before="$(mktemp)"; after="$(mktemp)"
  env_keys "${repo_tpl}" > "${keys}"
  local body; body="$(mktemp)"
  env_rebuild "${lang_tpl}" "${env}" "${keys}" "${body}" "${ENV_TXT_OTHER}"
  { echo "${ENV_LANG_MARK}${ENV_LANGUAGE}"; cat "${body}"; } > "${new}"
  rm -f "${body}"
  env_effective "${env}" > "${before}"
  env_effective "${new}" > "${after}"
  # Jede bisher wirksame Einstellung muss unverändert wirksam bleiben.
  local lost
  lost="$(comm -23 "${before}" "${after}")"
  if [[ -n "${lost}" ]]; then
    echo "    WARNUNG: Umbau der .env auf '${ENV_LANGUAGE}' abgebrochen - diese Einstellungen wären verändert worden:"
    printf '%s\n' "${lost}" | sed 's/=.*/=…/; s/^/      /'
    echo "    Die .env bleibt unverändert; es werden nur fehlende Variablen ergänzt."
    ENV_CONVERT_FAILED=1
    rm -f "${keys}" "${new}" "${before}" "${after}"
    return 1
  fi
  local gained; gained="$(comm -13 "${before}" "${after}" | sed 's/=.*//' | tr '\n' ' ')"
  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde die .env auf die Vorlage $(basename "${lang_tpl}") umbauen (eigene Werte bleiben erhalten)."
    [[ -n "${gained// /}" ]] && echo "    [DRY_RUN] dabei neu wirksam (Standardwerte der Vorlage): ${gained}"
  else
    backup_file "${env}"
    cat "${new}" > "${env}"
    echo "    .env auf Vorlage $(basename "${lang_tpl}") umgebaut; alle bisherigen Werte sind erhalten (geprüft)."
    ENV_CONVERTED=1
    [[ -n "${gained// /}" ]] && echo "    Neu wirksam (Standardwerte der Vorlage, wie bei einer Neuinstallation): ${gained}"
    echo "    Die vorherige Fassung liegt unter ${CONFIG_DIR}/backups/."
  fi
  rm -f "${keys}" "${new}" "${before}" "${after}"
  return 0
}

# Neu (1.27): Wirksame Einstellungen vor dem Abgleich merken. Ändern sie sich
# (z. B. neues DB-Passwort, ENV_OVERRIDE_*), wird der Dienst unten neu
# gestartet - vorher wirkte eine geänderte .env erst beim nächsten Neustart.
ENV_EFFECTIVE_BEFORE=""
[[ -f "${CONFIG_DIR}/.env" ]] && ENV_EFFECTIVE_BEFORE="$(env_effective "${CONFIG_DIR}/.env" | sha256sum)"
env_texts
ENV_ADDED_TOTAL=0; ENV_ADDED_UNTRANSLATED=0; ENV_CONVERTED=0; ENV_CONVERT_FAILED=0; ENV_CREATED=0
ENV_TEMPLATE_CHANGED=0; ENV_UNTRANSLATED_KEYS=""
ENV_TEMPLATE="$(find_env_template || true)"

# Neu in 1.26: Merken, ob sich die Vorlage im Repository seit dem letzten Lauf
# geändert hat (Prüfsumme in CONFIG_DIR), für den Hinweis in der Zusammenfassung.
ENV_TEMPLATE_SUM_FILE="${CONFIG_DIR}/.env-template.sha256"
if [[ -n "${ENV_TEMPLATE}" ]]; then
  ENV_TEMPLATE_SUM="$(sha256sum "${ENV_TEMPLATE}" | cut -d' ' -f1)"
  if [[ -f "${ENV_TEMPLATE_SUM_FILE}" && "$(cat "${ENV_TEMPLATE_SUM_FILE}" 2>/dev/null)" != "${ENV_TEMPLATE_SUM}" ]]; then
    ENV_TEMPLATE_CHANGED=1
  fi
  [[ "${DRY_RUN}" == "true" ]] || printf '%s\n' "${ENV_TEMPLATE_SUM}" > "${ENV_TEMPLATE_SUM_FILE}" 2>/dev/null || true
fi
ENV_LANG_TEMPLATE=""
if [[ -n "${ENV_LANGUAGE}" && -n "${ENV_TEMPLATE}" ]]; then
  ENV_LANG_TEMPLATE="$(env_lang_template "${ENV_LANGUAGE}" "${ENV_TEMPLATE}")"
  if [[ -z "${ENV_LANG_TEMPLATE}" ]]; then
    echo "    WARNUNG: ENV_LANGUAGE=${ENV_LANGUAGE}, aber ${ENV_TEMPLATE_DIR}/example.env.${ENV_LANGUAGE} fehlt - verwende die Vorlage aus dem Repository."
  elif [[ "${ENV_LANG_TEMPLATE}" != "${ENV_TEMPLATE}" ]]; then
    # Variablen des Repositorys, die die Übersetzung (noch) nicht kennt
    ENV_UNTRANSLATED_KEYS="$(comm -23 <(env_keys "${ENV_TEMPLATE}") <(env_keys "${ENV_LANG_TEMPLATE}") | tr '\n' ' ')"
  fi
fi

if [[ ! -f "${CONFIG_DIR}/.env" ]]; then
  if [[ -z "${ENV_TEMPLATE}" ]]; then
    echo "    WARNUNG: Keine Vorlage (example.env, .env.example, env.example) in ${OXICLOUD_HOME} gefunden."
    echo "    Es wird eine leere .env angelegt; die nötigen Werte setzt das Script unten selbst."
    [[ "${DRY_RUN}" == "true" ]] || : > "${CONFIG_DIR}/.env"
  elif [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde ${CONFIG_DIR}/.env aus $(basename "${ENV_LANG_TEMPLATE:-${ENV_TEMPLATE}}") anlegen."
  elif [[ -n "${ENV_LANG_TEMPLATE}" ]]; then
    : > "${CONFIG_DIR}/.env"
    env_convert_language "${ENV_LANG_TEMPLATE}" "${ENV_TEMPLATE}" >/dev/null || true
    [[ "${ENV_LANG_TEMPLATE}" != "${ENV_TEMPLATE}" ]] && env_append_missing "${ENV_LANG_TEMPLATE}" "${ENV_TEMPLATE}" >/dev/null
    echo "    .env aus $(basename "${ENV_LANG_TEMPLATE}") angelegt (Sprache: ${ENV_LANGUAGE})."
    ENV_CREATED=1
  else
    cp "${ENV_TEMPLATE}" "${CONFIG_DIR}/.env"
    echo "    .env aus $(basename "${ENV_TEMPLATE}") angelegt."
    ENV_CREATED=1
  fi
elif [[ -z "${ENV_TEMPLATE}" ]]; then
  echo "    Hinweis: Keine Vorlage (example.env, .env.example, env.example) gefunden - Abgleich übersprungen."
else
  if [[ -n "${ENV_LANG_TEMPLATE}" ]] && ! grep -qxF "${ENV_LANG_MARK}${ENV_LANGUAGE}" "${CONFIG_DIR}/.env"; then
    echo "    Baue .env auf die Sprache '${ENV_LANGUAGE}' um (Vorlage $(basename "${ENV_LANG_TEMPLATE}"))..."
    env_convert_language "${ENV_LANG_TEMPLATE}" "${ENV_TEMPLATE}" || ENV_LANG_TEMPLATE=""
  fi
  echo "    Gleiche .env mit der Vorlage ab (auch auskommentierte, optionale Variablen)..."
  env_append_missing "${ENV_LANG_TEMPLATE:-${ENV_TEMPLATE}}" "${ENV_TEMPLATE}"
fi

# Fix (1.27/8): Das sed-Escaping galt für den Trenner "/", verwendet wurde
# aber "#" - ein Wert mit "#" (z. B. URL mit Fragment) brach sed und damit das
# ganze Script ab. Jetzt awk; Schlüssel und Wert kommen über die Umgebung
# (ENVIRON), so dass keinerlei Zeichen im Wert eine Sonderbedeutung hat.
# Inhalt per "cat >" zurückschreiben, damit Rechte/Besitzer erhalten bleiben.
# Fix (1.30): Gibt es die Variable nur auskommentiert ("#KEY=" oder "# KEY="),
# wird die ERSTE solche Zeile an ihrer Stelle aktiviert, statt eine zweite
# Zeile ans Dateiende zu hängen. Eingerückte Beispiele im Erklärungstext
# ("#   KEY=...") bleiben unberührt. Die Datei wird dafür zweimal gelesen.
set_env_var() {
  local key="$1" value="$2" file="$3" tmp
  if [[ "${DRY_RUN}" == "true" ]]; then
    case "${key}" in
      *DATABASE_URL*|*CONNECTION_STRING*|*PASSWORD*|*SECRET*) echo "    [DRY_RUN] würde in ${file} setzen: ${key}=…" ;;
      *) echo "    [DRY_RUN] würde in ${file} setzen: ${key}=${value}" ;;
    esac
    return 0
  fi
  tmp="$(mktemp)"
  SEV_KEY="${key}" SEV_VALUE="${value}" awk '
    BEGIN { k = ENVIRON["SEV_KEY"]; v = ENVIRON["SEV_VALUE"]; n = length(k) + 1; found = 0; done = 0 }
    function commented(line,   t) {
      t = line
      if (t !~ /^#/) return 0
      sub(/^# ?/, "", t)
      return substr(t, 1, n) == k "="
    }
    FNR == NR { if (substr($0, 1, n) == k "=") active = 1; next }
    substr($0, 1, n) == k "=" { print k "=" v; found = 1; next }
    !active && !done && commented($0) { print k "=" v; found = 1; done = 1; next }
    { print }
    END { if (!found) print k "=" v }
  ' "${file}" "${file}" > "${tmp}"
  cat "${tmp}" > "${file}"
  rm -f "${tmp}"
}

# Fix (1.30): Die verwalteten Werte werden in einer Arbeitskopie gesetzt.
# Backup und Schreiben nur, wenn sich dadurch wirklich etwas ändert - bisher
# entstand bei jedem Lauf ein Backup, und echte Stände rotierten weg.
ENV_WORK="${CONFIG_DIR}/.env"
if [[ "${DRY_RUN}" != "true" ]]; then
  ENV_WORK="$(mktemp)"      # 600, enthält das DB-Passwort
  ENV_WORK_TMP="${ENV_WORK}"
  cat "${CONFIG_DIR}/.env" > "${ENV_WORK}"
fi
set_env_var "OXICLOUD_DB_CONNECTION_STRING" "${DATABASE_URL}" "${ENV_WORK}"
set_env_var "DATABASE_URL" "${DATABASE_URL}" "${ENV_WORK}"
set_env_var "OXICLOUD_STORAGE_PATH" "${STORAGE_DIR}" "${ENV_WORK}"
# 1.28: relativ zum Arbeitsverzeichnis = aktives Release-Verzeichnis, damit
# immer das zur Binary passende Frontend ausgeliefert wird. (OxiCloud sucht
# zuerst <Elternverzeichnis>/static-dist, hier also ./static-dist.)
set_env_var "OXICLOUD_STATIC_PATH" "./static-dist" "${ENV_WORK}"

if [[ "${ENABLE_PLUGINS}" == "true" ]]; then
  set_env_var "OXICLOUD_ENABLE_PLUGINS" "true" "${ENV_WORK}"
  echo "    OXICLOUD_ENABLE_PLUGINS gesetzt auf: true (Cargo-Feature 'plugins' wurde/wird mitgebaut)"
else
  echo "    Plugins deaktiviert (Standard) - OXICLOUD_ENABLE_PLUGINS unverändert gelassen"
fi

# Wirksamer Wert einer Variable in einer .env (letzte aktive Zeile gewinnt,
# wie bei systemd), ohne umschließende Anführungszeichen. Leer = nicht gesetzt.
env_get() {
  [[ -f "$2" ]] || return 0
  awk -v k="$1" '
    { line = $0; sub(/\r$/, "", line); sub(/^[ \t]*(export[ \t]+)?/, "", line)
      if (index(line, k "=") == 1) v = substr(line, length(k) + 2) }
    END { if (v ~ /^".*"$/ || v ~ /^\047.*\047$/) v = substr(v, 2, length(v) - 2); print v }
  ' "$2"
}

# 1.29: Port kommt aus OXICLOUD_PORT (install.conf) - bisher wurde er nie in
# die .env geschrieben, eine Änderung wirkte also nur auf den Health-Check.
set_env_var "OXICLOUD_SERVER_PORT" "${OXICLOUD_PORT}" "${ENV_WORK}"

if [[ -n "${ENV_OVERRIDE_SERVER_HOST}" ]]; then
  set_env_var "OXICLOUD_SERVER_HOST" "${ENV_OVERRIDE_SERVER_HOST}" "${ENV_WORK}"
  echo "    OXICLOUD_SERVER_HOST gesetzt auf: ${ENV_OVERRIDE_SERVER_HOST}"
fi
if [[ -n "${ENV_OVERRIDE_BASE_URL}" ]]; then
  set_env_var "OXICLOUD_BASE_URL" "${ENV_OVERRIDE_BASE_URL}" "${ENV_WORK}"
  echo "    OXICLOUD_BASE_URL gesetzt auf: ${ENV_OVERRIDE_BASE_URL}"
fi
# 1.29: Reverse Proxy - echte Client-IPs nur von dessen Adresse(n) annehmen.
if [[ -n "${REVERSE_PROXY_IPS}" ]]; then
  set_env_var "OXICLOUD_TRUST_PROXY_CIDR" "${PROXY_CIDRS_CSV}" "${ENV_WORK}"
  echo "    OXICLOUD_TRUST_PROXY_CIDR gesetzt auf: ${PROXY_CIDRS_CSV}"
fi
if [[ "${DRY_RUN}" != "true" ]]; then
  if ! cmp -s "${ENV_WORK}" "${CONFIG_DIR}/.env"; then
    backup_file "${CONFIG_DIR}/.env"
    cat "${ENV_WORK}" > "${CONFIG_DIR}/.env"   # gleiche Datei (Inode): Rechte/ACL bleiben
    echo "    Verwaltete Werte in der .env aktualisiert."
  fi
  rm -f "${ENV_WORK}"
  ENV_WORK_TMP=""
fi

# ---- Erreichbarkeit prüfen (1.29: anhand der WIRKSAMEN .env-Werte) ---------
# Bisher wurde nur ein per ENV_OVERRIDE_SERVER_HOST gesetzter Wert geprüft.
# Der Standard der example.env ist aber 0.0.0.0 (alle Schnittstellen) - genau
# der Fall blieb ohne Hinweis.
EFF_HOST="$(env_get OXICLOUD_SERVER_HOST "${CONFIG_DIR}/.env")"
EFF_BASE_URL="$(env_get OXICLOUD_BASE_URL "${CONFIG_DIR}/.env")"
EFF_TRUST_CIDR="$(env_get OXICLOUD_TRUST_PROXY_CIDR "${CONFIG_DIR}/.env")"
EFF_HOST_PLAIN="${EFF_HOST#[}"; EFF_HOST_PLAIN="${EFF_HOST_PLAIN%]}"
case "${EFF_HOST_PLAIN}" in
  ""|127.*|localhost|::1) LISTEN_SCOPE="local" ;;   # OxiCloud-Standard ohne Wert: 127.0.0.1
  0.0.0.0|::)             LISTEN_SCOPE="all" ;;
  *)                      LISTEN_SCOPE="ip" ;;
esac
case "${LISTEN_SCOPE}" in
  local) echo "    OxiCloud lauscht nur lokal (${EFF_HOST_PLAIN:-127.0.0.1}:${OXICLOUD_PORT})." ;;
  all)   echo "    OxiCloud lauscht auf allen Netzwerkschnittstellen (${EFF_HOST_PLAIN}:${OXICLOUD_PORT})." ;;
  ip)    echo "    OxiCloud lauscht auf ${EFF_HOST_PLAIN}:${OXICLOUD_PORT}." ;;
esac

NET_WARNINGS=()
if [[ "${LISTEN_SCOPE}" == "local" && -n "${REVERSE_PROXY_IPS}" ]] && ! proxy_ips_are_local; then
  NET_WARNINGS+=("OxiCloud lauscht nur auf ${EFF_HOST_PLAIN:-127.0.0.1}, der Reverse Proxy (${REVERSE_PROXY_IPS}) läuft aber auf einem anderen Rechner und erreicht den Dienst so nicht. ENV_OVERRIDE_SERVER_HOST=\"0.0.0.0\" setzen (Zugriff begrenzt dann der Port-Schutz).")
fi
if [[ "${LISTEN_SCOPE}" != "local" && -z "${REVERSE_PROXY_IPS}" ]]; then
  NET_WARNINGS+=("Port ${OXICLOUD_PORT} ist im Netz für JEDEN erreichbar (unverschlüsselt, an einem Reverse Proxy vorbei). Mit REVERSE_PROXY_IPS in ${INSTALL_CONF} wird er auf den Proxy beschränkt.")
fi
if [[ -z "${EFF_BASE_URL}" && ( "${LISTEN_SCOPE}" != "local" || -n "${REVERSE_PROXY_IPS}" ) ]]; then
  NET_WARNINGS+=("OXICLOUD_BASE_URL ist nicht gesetzt - die Anmeldung über eine Domain schlägt dann fehl, Freigabe-Links zeigen auf http://${EFF_HOST_PLAIN:-127.0.0.1}:${OXICLOUD_PORT}. ENV_OVERRIDE_BASE_URL=\"https://deine.domain\" in ${INSTALL_CONF} setzen.")
elif [[ -n "${REVERSE_PROXY_IPS}" && "${EFF_BASE_URL}" == http://* ]]; then
  NET_WARNINGS+=("OXICLOUD_BASE_URL beginnt mit http:// - hinter einem HTTPS-Proxy sind die Login-Cookies dann nicht 'Secure'. Die öffentliche https://-Adresse eintragen.")
fi
if [[ -z "${REVERSE_PROXY_IPS}" && -z "${EFF_TRUST_CIDR}" && -n "${EFF_BASE_URL}" && "${EFF_BASE_URL}" == https://* && "${LISTEN_SCOPE}" != "local" ]]; then
  NET_WARNINGS+=("Läuft OxiCloud hinter einem Reverse Proxy, dessen IP in REVERSE_PROXY_IPS eintragen - sonst sieht OxiCloud alle Zugriffe als vom Proxy kommend (gemeinsame Rate-Limits/Sperren für alle Benutzer).")
fi
for w in "${NET_WARNINGS[@]}"; do
  echo "    WARNUNG: ${w}" | fold -s -w 96 | sed '2,$s/^/             /'
done

# ---- Port-Schutz: nur der Reverse Proxy darf auf den OxiCloud-Port (1.29) ---
# Eigene nftables-Tabelle, die AUSSCHLIESSLICH den OxiCloud-Port betrifft
# (SSH und alles andere bleiben unberührt; vorhandene Firewall-Regeln anderer
# Tabellen gelten weiter). Erlaubt: lokale Zugriffe (lo) und die Adressen aus
# REVERSE_PROXY_IPS. Geladen über eine eigene systemd-Unit, damit der Schutz
# auch nach einem Neustart vor OxiCloud aktiv ist.
PORT_GUARD_FILE="${CONFIG_DIR}/port-guard.nft"
PORT_GUARD_UNIT="/etc/systemd/system/oxicloud-port-guard.service"
PORT_GUARD_STATE="aus"
if [[ -n "${REVERSE_PROXY_IPS}" && "${RESTRICT_PORT_TO_PROXY}" == "true" && "${LISTEN_SCOPE}" != "local" ]]; then
  if ! command -v nft &>/dev/null; then
    if [[ "${DRY_RUN}" == "true" ]]; then
      echo "    [DRY_RUN] würde Paket nftables installieren."
    else
      echo "    Installiere nftables für den Port-Schutz..."
      apt-get install -y -qq nftables || { apt-get update -qq && apt-get install -y -qq nftables; }
    fi
  fi
  GUARD_NEW="$(mktemp)"
  NFT_ERR="$(mktemp)"   # Fix (1.30): statt fester Datei /tmp/oxicloud-nft.err
  {
    echo "# Von install-oxicloud.sh verwaltet - Änderungen über REVERSE_PROXY_IPS in ${INSTALL_CONF}."
    echo "# Port ${OXICLOUD_PORT}/tcp nur für: lokal + ${REVERSE_PROXY_IPS}"
    echo "add table inet oxicloud_guard"
    echo "delete table inet oxicloud_guard"
    echo "table inet oxicloud_guard {"
    echo "  chain input {"
    echo "    type filter hook input priority filter; policy accept;"
    echo "    tcp dport ${OXICLOUD_PORT} iifname \"lo\" accept"
    [[ -n "${PROXY_V4}" ]] && echo "    tcp dport ${OXICLOUD_PORT} ip saddr { ${PROXY_V4// /, } } accept"
    [[ -n "${PROXY_V6}" ]] && echo "    tcp dport ${OXICLOUD_PORT} ip6 saddr { ${PROXY_V6// /, } } accept"
    echo "    tcp dport ${OXICLOUD_PORT} counter drop"
    echo "  }"
    echo "}"
  } > "${GUARD_NEW}"
  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde Port-Schutz einrichten (Port ${OXICLOUD_PORT} nur für ${REVERSE_PROXY_IPS}):"
    sed 's/^/      /' "${GUARD_NEW}"
    PORT_GUARD_STATE="[DRY_RUN]"
  elif ! nft -c -f "${GUARD_NEW}" 2>"${NFT_ERR}"; then
    echo "    WARNUNG: Port-Schutz konnte nicht geprüft/geladen werden ($(head -1 "${NFT_ERR}"))." >&2
    echo "    Port ${OXICLOUD_PORT} bleibt ungeschützt - bitte selbst per Firewall auf den Proxy beschränken." >&2
    PORT_GUARD_STATE="FEHLER"
  else
    if ! cmp -s "${GUARD_NEW}" "${PORT_GUARD_FILE}"; then
      install -m 640 "${GUARD_NEW}" "${PORT_GUARD_FILE}"
      echo "    Port-Schutz aktualisiert: Port ${OXICLOUD_PORT} nur für ${REVERSE_PROXY_IPS} (und lokal)."
    fi
    cat > "${PORT_GUARD_UNIT}.new" <<EOF
[Unit]
Description=OxiCloud: Port ${OXICLOUD_PORT} nur für den Reverse Proxy (nftables)
Before=oxicloud.service
After=network-pre.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$(command -v nft) -f ${PORT_GUARD_FILE}
ExecStop=$(command -v nft) delete table inet oxicloud_guard

[Install]
WantedBy=multi-user.target
EOF
    if ! cmp -s "${PORT_GUARD_UNIT}.new" "${PORT_GUARD_UNIT}"; then
      mv "${PORT_GUARD_UNIT}.new" "${PORT_GUARD_UNIT}"
      systemctl daemon-reload
    else
      rm -f "${PORT_GUARD_UNIT}.new"
    fi
    systemctl enable -q oxicloud-port-guard.service
    systemctl restart oxicloud-port-guard.service   # lädt die Regeln (neu)
    PORT_GUARD_STATE="aktiv (Port ${OXICLOUD_PORT} nur für ${REVERSE_PROXY_IPS})"
  fi
  rm -f "${GUARD_NEW}" "${NFT_ERR}"
elif [[ -f "${PORT_GUARD_UNIT}" ]]; then
  # Proxy-Beschränkung wurde abgeschaltet -> Regeln entfernen.
  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde den Port-Schutz entfernen."
  else
    systemctl disable -q --now oxicloud-port-guard.service 2>/dev/null || true
    nft delete table inet oxicloud_guard 2>/dev/null || true
    rm -f "${PORT_GUARD_UNIT}" "${PORT_GUARD_FILE}"
    systemctl daemon-reload
    echo "    Port-Schutz entfernt (REVERSE_PROXY_IPS leer bzw. RESTRICT_PORT_TO_PROXY=false)."
  fi
fi

if [[ "${DRY_RUN}" != "true" ]]; then
  chown root:"${OXICLOUD_USER}" "${CONFIG_DIR}/.env"
  chmod 640 "${CONFIG_DIR}/.env"
  # 1.30: Web-Editor oxicloud-envedit - Leserecht nur auf diese Dateien.
  if id -u oxicloud-envedit &>/dev/null && command -v setfacl &>/dev/null; then
    setfacl -m u:oxicloud-envedit:x "${CONFIG_DIR}" 2>/dev/null || true
    # 1.31: auch die englische Vorlage im Repository (git ersetzt sie bei Updates).
    setfacl -m u:oxicloud-envedit:x "${OXICLOUD_HOME}" 2>/dev/null || true
    for acl_file in "${CONFIG_DIR}/.env" "${ENV_TEMPLATE_DIR}/example.env.de" "${ENV_TEMPLATE:-}"; do
      [[ -f "${acl_file}" ]] && { setfacl -m u:oxicloud-envedit:r "${acl_file}" 2>/dev/null || true; }
    done
  fi
fi
ENV_EFFECTIVE_CHANGED=0
if [[ "${DRY_RUN}" != "true" && -n "${ENV_EFFECTIVE_BEFORE}" \
      && "$(env_effective "${CONFIG_DIR}/.env" | sha256sum)" != "${ENV_EFFECTIVE_BEFORE}" ]]; then
  ENV_EFFECTIVE_CHANGED=1
  echo "    Wirksame .env-Einstellungen haben sich geändert - Dienst wird unten neu gestartet."
fi

# 1.28: Neue Einstellungen späterer Script-Versionen samt Erklärung an
# install.conf anhängen (gleiches Verfahren wie bei der .env).
CONF_ADDED=""
if [[ -f "${INSTALL_CONF}" && -r "${SCRIPT_PATH}" && "${CONF_STATE}" == "geladen" ]]; then
  CONF_TPL="$(mktemp)"; CONF_ADD="$(mktemp)"; CONF_STAT="$(mktemp)"
  config_block_of "${SCRIPT_PATH}" > "${CONF_TPL}"
  env_missing_blocks "${CONF_TPL}" "${INSTALL_CONF}" "${CONF_ADD}" "${CONF_STAT}"
  CONF_ADDED="$(sed -n '2p' "${CONF_STAT}" | xargs)"
  if [[ -n "${CONF_ADDED}" ]]; then
    if [[ "${DRY_RUN}" == "true" ]]; then
      echo "    [DRY_RUN] würde neue Einstellungen in ${INSTALL_CONF} ergänzen: ${CONF_ADDED}"
    else
      backup_file "${INSTALL_CONF}"
      { echo ""; echo "# ---- Ergänzt von install-oxicloud.sh ${SCRIPT_VERSION} am $(date '+%Y-%m-%d') (Standardwerte) ----"; cat "${CONF_ADD}"; } >> "${INSTALL_CONF}"
      echo "    Neue Einstellungen in ${INSTALL_CONF} ergänzt: ${CONF_ADDED}"
    fi
  fi
  rm -f "${CONF_TPL}" "${CONF_ADD}" "${CONF_STAT}"
fi

###############################################################################
step "Build"
###############################################################################
# Legt ein Release-Verzeichnis aus dem aktuellen Build-Stand im Repository an:
# Binary, Frontend (static-dist), Themes (resources/themes) und Migrationen.
# Der Dienst läuft später MIT diesem Verzeichnis als Arbeitsverzeichnis, alle
# relativen Pfade (./static-dist, ./resources/themes) zeigen also auf genau
# die Dateien, die zu dieser Binary gehören.
assemble_release() {
  local hash feat name dir tmpdir
  hash="$(git_oxi rev-parse --short HEAD)"
  feat=""; [[ -n "${BUILD_FEATURES}" ]] && feat="-plugins"
  name="${hash}${feat}-$(date '+%Y%m%d-%H%M%S')"
  dir="${RELEASES_DIR}/${name}"
  tmpdir="${RELEASES_DIR}/.incoming-${name}"
  for f in target/release/oxicloud static-dist resources/themes migrations; do
    [[ -e "${OXICLOUD_HOME}/${f}" ]] || { echo "Fehler: ${OXICLOUD_HOME}/${f} fehlt - Build unvollständig?" >&2; exit 1; }
  done
  as_oxicloud "
    mkdir -p '${RELEASES_DIR}'
    rm -rf '${tmpdir}'
    mkdir -p '${tmpdir}/resources'
    cp target/release/oxicloud '${tmpdir}/oxicloud'
    cp -a static-dist '${tmpdir}/static-dist'
    cp -a resources/themes '${tmpdir}/resources/themes'
    cp -a migrations '${tmpdir}/migrations'
    git rev-parse HEAD > '${tmpdir}/COMMIT'
    mv '${tmpdir}' '${dir}'
  "
  chmod 755 "${dir}/oxicloud"
  printf '%s\t%s\n' "${BUILD_KEY}" "${dir}" > "${BUILD_STATE_FILE}"
  TARGET_RELEASE="${dir}"
  echo "    Release angelegt: ${dir}"
}

if [[ "${NEED_BUILD}" -eq 1 ]]; then
  if [[ "${ACTUAL_DISK_GB}" -lt "${DISK_ABORT_THRESHOLD_GB}" ]]; then
    echo "FEHLER: Nur noch ca. ${ACTUAL_DISK_GB} GB frei unter ${OXICLOUD_HOME%/*}" >&2
    echo "(kritischer Schwellwert: ${DISK_ABORT_THRESHOLD_GB} GB). Breche vor dem Build ab." >&2
    echo "Bitte Speicherplatz freigeben (z.B. alte Releases unter ${RELEASES_DIR}," >&2
    echo "alte DB-Backups unter ${DB_BACKUP_DIR}, apt-get clean) und erneut versuchen." >&2
    exit 1
  fi
  print_build_resource_banner
  echo "    Der laufende Dienst bleibt während des Builds unverändert in Betrieb."

  # Vorübergehender Swap bei wenig RAM (1.27/11: eigene Datei, kein fstab).
  if [[ "${ACTUAL_RAM_GB}" -lt "${RECOMMENDED_BUILD_RAM_GB}" && -z "$(swapon --show --noheadings 2>/dev/null)" ]]; then
    if [[ "${ACTUAL_DISK_GB}" -lt $(( SWAP_SIZE_GB + 10 )) ]]; then
      echo "    Wenig RAM und kein Swap - für ${SWAP_SIZE_GB} GB Build-Swap ist aber zu wenig Platz frei. Baue ohne Swap."
    elif [[ "${DRY_RUN}" == "true" ]]; then
      echo "    [DRY_RUN] würde vorübergehend ${SWAP_SIZE_GB} GB Swap anlegen (${SWAP_FILE})."
    else
      echo "    Wenig RAM und kein Swap aktiv: lege vorübergehend ${SWAP_SIZE_GB} GB Swap an (${SWAP_FILE})..."
      swapoff "${SWAP_FILE}" 2>/dev/null || true
      rm -f "${SWAP_FILE}"
      SWAP_AUTO_CREATED=1
      ( umask 077
        : > "${SWAP_FILE}"
        chattr +C "${SWAP_FILE}" 2>/dev/null || true
        fallocate -l "${SWAP_SIZE_GB}G" "${SWAP_FILE}" 2>/dev/null \
          || dd if=/dev/zero of="${SWAP_FILE}" bs=1M count=$(( SWAP_SIZE_GB * 1024 )) status=none
      ) && chmod 600 "${SWAP_FILE}" && mkswap "${SWAP_FILE}" >/dev/null && swapon "${SWAP_FILE}" \
        && SWAP_OK=1 || SWAP_OK=0
      if [[ "${SWAP_OK}" -eq 1 ]]; then
        echo "    Swap aktiv; wird nach diesem Lauf automatisch wieder entfernt."
      else
        echo "    WARNUNG: Swap konnte nicht aktiviert werden. Baue ohne Swap weiter." >&2
        swapoff "${SWAP_FILE}" 2>/dev/null || true
        rm -f "${SWAP_FILE}"
        SWAP_AUTO_CREATED=0
      fi
    fi
  fi

  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "    [DRY_RUN] würde Frontend + Release-Binary bauen und als Release ablegen."
    step_note "DRY_RUN"
  else
    run_long frontend "Frontend bauen (npm)" plain -- \
      as_oxicloud 'cd frontend && npm ci --no-audit --no-fund && npm run build' \
      || { rm -f "${RUN_LONG_OUTPUT}"; echo "FEHLER: Frontend-Build fehlgeschlagen. Der Dienst läuft unverändert weiter." >&2; exit 1; }
    rm -f "${RUN_LONG_OUTPUT}"

    # Der Build braucht keine Datenbank (keine sqlx-Compile-Zeit-Makros);
    # wie im offiziellen Dockerfile nur ein Platzhalter ohne Passwort.
    CARGO_CMD="DATABASE_URL=postgres://localhost/oxicloud cargo build --release --bin oxicloud"
    # Fix (1.27/6): Zweiter Versuch ohne --locked nur bei veralteter Cargo.lock.
    if ! run_long cargo "OxiCloud kompilieren (Release)" cargo -- \
         as_oxicloud "${CARGO_CMD} --locked ${BUILD_FEATURES}"; then
      if grep -q -- '--locked was passed' "${RUN_LONG_OUTPUT}"; then
        rm -f "${RUN_LONG_OUTPUT}"
        echo "    Die eingecheckte Cargo.lock passt nicht zur Cargo.toml - baue einmal ohne"
        echo "    --locked (cargo ergänzt nur die fehlenden Einträge)..."
        run_long cargo "OxiCloud kompilieren (ohne --locked)" cargo -- \
          as_oxicloud "${CARGO_CMD} ${BUILD_FEATURES}" \
          || { rm -f "${RUN_LONG_OUTPUT}"; echo "FEHLER: cargo build fehlgeschlagen. Der Dienst läuft unverändert weiter." >&2; exit 1; }
        git_oxi checkout -q -- Cargo.lock
      else
        rm -f "${RUN_LONG_OUTPUT}"
        echo "FEHLER: cargo build fehlgeschlagen (siehe oben/Log). Der Dienst läuft unverändert weiter." >&2
        exit 1
      fi
    fi
    rm -f "${RUN_LONG_OUTPUT}"
    assemble_release
    step_note "neu gebaut"
  fi
elif [[ "${ADOPT_LEGACY}" -eq 1 ]]; then
  echo "    Übernehme vorhandenen Build (${NEW_REV:0:8}) ins neue Release-Format..."
  run assemble_release
  step_note "übernommen, ohne Kompilieren"
else
  echo "    Übersprungen - keine Änderungen seit dem letzten Build."
  step_note "übersprungen"
fi

###############################################################################
step "Bereitstellung"
###############################################################################
CURRENT_REAL="$(readlink -f "${CURRENT_LINK}" 2>/dev/null || true)"
NEED_DEPLOY=0
if [[ -n "${TARGET_RELEASE}" && "${TARGET_RELEASE}" != "${CURRENT_REAL}" ]]; then
  NEED_DEPLOY=1
elif [[ "${DRY_RUN}" == "true" && ( "${NEED_BUILD}" -eq 1 || "${ADOPT_LEGACY}" -eq 1 ) ]]; then
  NEED_DEPLOY=1
fi

# ---- Ausstehende Migrationen? ----------------------------------------------
# Migrationen kommen aus dem Release, das gleich aktiv wird (sonst aus dem
# Repository). Nur wenn etwas aussteht, wird gestoppt und gesichert.
MIG_SOURCE="${OXICLOUD_HOME}/migrations"
[[ -n "${TARGET_RELEASE}" && -d "${TARGET_RELEASE}/migrations" ]] && MIG_SOURCE="${TARGET_RELEASE}/migrations"
MIG_PENDING=0
MIG_REASON=""
if [[ "${DRY_RUN}" == "true" ]]; then
  echo "    [DRY_RUN] Migrationsstatus nicht geprüft."
else
  MIG_INFO="$(as_oxicloud_with_db "sqlx migrate info --source '${MIG_SOURCE}'" 2>&1)" || MIG_INFO_FAILED=1
  clear_err
  # Format von "sqlx migrate info": <version>/installed|pending <beschreibung>
  MIG_PENDING_COUNT="$(grep -cE '^[0-9]+/pending' <<< "${MIG_INFO}" || true)"
  if [[ "${MIG_INFO_FAILED:-0}" -eq 1 ]]; then
    MIG_PENDING=1; MIG_REASON="Status unklar (sqlx migrate info fehlgeschlagen)"
  elif grep -qi 'different checksum' <<< "${MIG_INFO}"; then
    MIG_PENDING=1; MIG_REASON="geänderte Migration erkannt"
  elif [[ "${MIG_PENDING_COUNT}" -gt 0 ]]; then
    MIG_PENDING=1; MIG_REASON="${MIG_PENDING_COUNT} ausstehend"
  fi
  if [[ "${MIG_PENDING}" -eq 1 ]]; then
    echo "    Datenbank-Migrationen: ${MIG_REASON}."
  else
    echo "    Datenbank-Migrationen: alle angewendet."
  fi
fi

# ---- systemd-Unit (1.27/3+4, ab 1.28 aus dem Release-Verzeichnis) ----------
UNIT_RW_PATHS="${STORAGE_DIR}"
for extra_rw in ${SERVICE_EXTRA_RW_PATHS}; do
  UNIT_RW_PATHS="${UNIT_RW_PATHS} -${extra_rw}"
done
UNIT_HARDENING=""
if [[ "${SERVICE_HARDENING}" == "true" ]]; then
  UNIT_HARDENING="PrivateDevices=true
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectKernelLogs=true
ProtectControlGroups=true
ProtectClock=true
ProtectHostname=true
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6 AF_NETLINK
RestrictNamespaces=true
RestrictRealtime=true
RestrictSUIDSGID=true
LockPersonality=true
CapabilityBoundingSet=
AmbientCapabilities=
SystemCallArchitectures=native
SystemCallFilter=@system-service
SystemCallErrorNumber=EPERM
UMask=0027"
fi
UNIT_NEW="$(mktemp)"
cat > "${UNIT_NEW}" <<EOF
[Unit]
Description=OxiCloud - self-hosted cloud storage
After=network.target postgresql.service
Requires=postgresql.service

[Service]
Type=simple
User=${OXICLOUD_USER}
# Arbeitsverzeichnis = aktives Release (Binary, Frontend und Themes passen
# zusammen). systemd löst den Symlink beim Start auf.
WorkingDirectory=${CURRENT_LINK}
EnvironmentFile=${CONFIG_DIR}/.env
ExecStart=${CURRENT_LINK}/oxicloud
Restart=on-failure
RestartSec=5

NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=${UNIT_RW_PATHS}
${UNIT_HARDENING}

[Install]
WantedBy=multi-user.target
EOF
UNIT_CHANGED=0
UNIT_PREV_BACKUP=""
if ! cmp -s "${UNIT_NEW}" "${UNIT_FILE}"; then
  UNIT_CHANGED=1
fi

# ---- DB-Backup + Migration (nur wenn nötig) --------------------------------
DB_BACKUP_FILE=""
MIGRATIONS_APPLIED=0
create_db_backup() {
  DB_BACKUP_FILE="${DB_BACKUP_DIR}/${DB_NAME}-$(date '+%Y%m%d-%H%M%S').sql.gz"
  if ( umask 077; runuser -u postgres -- pg_dump "${DB_NAME}" | gzip > "${DB_BACKUP_FILE}" ); then
    echo "    DB-Backup angelegt: ${DB_BACKUP_FILE} ($(du -h "${DB_BACKUP_FILE}" | cut -f1))"
    prune_newest "${DB_BACKUP_DIR}" "${DB_NAME}-*.sql.gz" "${DB_BACKUP_KEEP}"
  else
    rm -f "${DB_BACKUP_FILE}"
    echo "FEHLER: Datenbank-Backup ist fehlgeschlagen, breche vor der Migration ab." >&2
    exit 1
  fi
}
run_migrations() {
  as_oxicloud_with_db "sqlx migrate run --source '${MIG_SOURCE}'"
}
migrate_with_repair() {
  local out status=0 modified
  out="$(run_migrations 2>&1)" || status=$?
  clear_err
  [[ -n "${out}" ]] && printf '%s\n' "${out}" | sed 's/^/    /'
  [[ "${status}" -eq 0 ]] && return 0
  modified="$(grep -oP 'migration \K[0-9]+(?= was previously applied but has been modified)' <<< "${out}" | head -1 || true)"
  if [[ -z "${modified}" ]]; then
    echo "FEHLER: Migration fehlgeschlagen (siehe oben). Backup: ${DB_BACKUP_FILE}" >&2
    return "${status}"
  fi
  echo "" >&2
  echo "WARNUNG: Migration ${modified} wurde bereits angewendet, ihr Inhalt wurde seitdem" >&2
  echo "aber geändert (sqlx-Checksummen-Mismatch) - Upstream hat eine ausgelieferte" >&2
  echo "Migration nachträglich umgeschrieben. Empfehlung: OXICLOUD_VERSION_PIN in" >&2
  echo "${INSTALL_CONF} auf einen festen Release-Tag setzen." >&2
  if [[ "${AUTO_REPAIR_MODIFIED_MIGRATIONS}" != "true" ]]; then
    echo "AUTO_REPAIR_MODIFIED_MIGRATIONS ist false: kein automatischer Eingriff. Bitte prüfen," >&2
    echo "ob die Änderung ein sicherer/idempotenter Rewrite ist, dann ggf. von Hand:" >&2
    echo "  runuser -u postgres -- psql -d '${DB_NAME}' -c \"DELETE FROM _sqlx_migrations WHERE version = ${modified};\"" >&2
    echo "und das Script erneut ausführen." >&2
    return "${status}"
  fi
  echo "AUTO_REPAIR_MODIFIED_MIGRATIONS=true: entferne Tracking-Eintrag ${modified} und wiederhole..." >&2
  # Hinweis: Diese Funktion läuft in einer if-Bedingung (dort gilt set -e
  # nicht) - deshalb jeder Schritt mit explizitem Fehler-Rückgabewert.
  PGPASSWORD="${DB_PASS}" psql -q -h localhost -U "${DB_USER}" -d "${DB_NAME}" \
    -c "DELETE FROM _sqlx_migrations WHERE version = ${modified};" || return 1
  run_migrations || return 1
  echo "    Migration ${modified} wurde mit dem neuen Inhalt erneut angewendet." >&2
}

RESTARTED=0
if [[ "${DRY_RUN}" == "true" ]]; then
  [[ "${NEED_DEPLOY}" -eq 1 ]] && echo "    [DRY_RUN] würde Dienst stoppen, ggf. sichern+migrieren, auf das neue Release umschalten und starten."
  if [[ "${UNIT_CHANGED}" -eq 1 ]]; then
    echo "    [DRY_RUN] würde ${UNIT_FILE} aktualisieren:"
    if [[ -f "${UNIT_FILE}" ]]; then diff -u "${UNIT_FILE}" "${UNIT_NEW}" | sed 's/^/      /' || true; fi
  fi
  step_note "DRY_RUN"
elif [[ "${NEED_DEPLOY}" -eq 1 || "${MIG_PENDING}" -eq 1 ]]; then
  SERVICE_WAS_ACTIVE=0
  systemctl is-active --quiet oxicloud && SERVICE_WAS_ACTIVE=1
  DOWNTIME_START="$(date +%s)"
  if [[ "${SERVICE_WAS_ACTIVE}" -eq 1 ]]; then
    echo "    Stoppe OxiCloud (Wartungsfenster beginnt)..."
    SERVICE_STOPPED_BY_US=1
    systemctl stop oxicloud
  fi
  if [[ "${MIG_PENDING}" -eq 1 ]]; then
    create_db_backup
    echo "    Führe Datenbank-Migrationen aus..."
    if ! migrate_with_repair; then
      clear_err
      exit 1   # EXIT-Trap startet den bisherigen Dienst wieder
    fi
    MIGRATIONS_APPLIED=1
  fi
  if [[ "${NEED_DEPLOY}" -eq 1 ]]; then
    as_user "${OXICLOUD_USER}" ln -sfn "${TARGET_RELEASE}" "${CURRENT_LINK}"
    echo "    'current' -> ${TARGET_RELEASE}"
  fi
  if [[ "${UNIT_CHANGED}" -eq 1 ]]; then
    [[ -f "${UNIT_FILE}" ]] && { backup_file "${UNIT_FILE}"; UNIT_PREV_BACKUP="${LAST_BACKUP_PATH}"; }
    install -m 644 "${UNIT_NEW}" "${UNIT_FILE}"
    echo "    systemd-Unit aktualisiert."
  fi
  systemctl daemon-reload
  systemctl enable -q oxicloud
  systemctl restart oxicloud
  SERVICE_STOPPED_BY_US=0
  RESTARTED=1
  echo "    OxiCloud gestartet (Dienst war $(fmt_dur $(( $(date +%s) - DOWNTIME_START ))) nicht erreichbar)."
  DEPLOY_NOTE=""
  [[ ${NEED_DEPLOY} -eq 1 ]] && DEPLOY_NOTE="neues Release"
  [[ ${MIGRATIONS_APPLIED} -eq 1 ]] && DEPLOY_NOTE="${DEPLOY_NOTE:+${DEPLOY_NOTE}, }Migration"
  step_note "${DEPLOY_NOTE}"
elif [[ "${UNIT_CHANGED}" -eq 1 || "${ENV_EFFECTIVE_CHANGED}" -eq 1 ]]; then
  if [[ "${UNIT_CHANGED}" -eq 1 ]]; then
    [[ -f "${UNIT_FILE}" ]] && { backup_file "${UNIT_FILE}"; UNIT_PREV_BACKUP="${LAST_BACKUP_PATH}"; }
    install -m 644 "${UNIT_NEW}" "${UNIT_FILE}"
    echo "    systemd-Unit aktualisiert."
  fi
  systemctl daemon-reload
  systemctl enable -q oxicloud
  systemctl restart oxicloud
  RESTARTED=1
  echo "    Dienst neu gestartet ($( [[ ${UNIT_CHANGED} -eq 1 ]] && echo "geänderte Unit" || echo "geänderte .env" ))."
  step_note "Neustart"
else
  systemctl enable -q --now oxicloud
  echo "    Keine Änderungen - Dienst läuft weiter."
  step_note "unverändert"
fi
UNIT_NEW_SAVED="${UNIT_NEW}"   # wird nach der Prüfung gelöscht

###############################################################################
step "Prüfung"
###############################################################################
# Fix (1.29): Geprüft wird die Adresse, auf der OxiCloud laut .env wirklich
# lauscht. Bisher wurde der Check bei jedem ENV_OVERRIDE_SERVER_HOST außer
# 0.0.0.0/:: übersprungen - auch bei 127.0.0.1, obwohl genau dort geprüft wird.
case "${EFF_HOST_PLAIN:-}" in
  ""|0.0.0.0|localhost) HEALTH_CHECK_HOST="127.0.0.1" ;;
  ::|::1)               HEALTH_CHECK_HOST="[::1]" ;;
  *:*)                  HEALTH_CHECK_HOST="[${EFF_HOST_PLAIN}]" ;;
  *)                    HEALTH_CHECK_HOST="${EFF_HOST_PLAIN}" ;;
esac
check_health() {
  local code expected
  code="$(curl -s -o /dev/null -w '%{http_code}' -m 5 "http://${HEALTH_CHECK_HOST}:${OXICLOUD_PORT}${HEALTH_CHECK_PATH}" 2>/dev/null)" || return 1
  for expected in ${HEALTH_CHECK_EXPECTED_CODES}; do
    [[ "${code}" == "${expected}" ]] && return 0
  done
  return 1
}
wait_healthy() {
  local i
  for i in $(seq 1 "${HEALTH_RETRIES}"); do
    sleep 2
    if systemctl is-active --quiet oxicloud && check_health; then
      return 0
    fi
  done
  return 1
}
mark_current_good() {
  as_user "${OXICLOUD_USER}" ln -sfn "$(readlink -f "${CURRENT_LINK}")" "${CURRENT_GOOD_LINK}"
  echo "    'current-good' -> $(readlink -f "${CURRENT_GOOD_LINK}")"
}
# Spielt ein DB-Backup ein. Die bestehende DB wird nur umbenannt, nicht gelöscht.
restore_db_from_backup() {
  local dump="$1" failed_db
  failed_db="${DB_NAME}_failed_$(date '+%Y%m%d%H%M%S')"
  # Läuft in einer ||-Bedingung (kein set -e) - Fehler explizit behandeln.
  pg_admin -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname='${DB_NAME}' AND pid <> pg_backend_pid();" >/dev/null || return 1
  pg_admin -c "ALTER DATABASE ${DB_NAME} RENAME TO ${failed_db};" || return 1
  if ! pg_admin -c "CREATE DATABASE ${DB_NAME} OWNER ${DB_USER};"; then
    pg_admin -c "ALTER DATABASE ${failed_db} RENAME TO ${DB_NAME};" || true
    return 1
  fi
  if ! gunzip -c "${dump}" | runuser -u postgres -- psql -q -v ON_ERROR_STOP=1 -d "${DB_NAME}" >/dev/null; then
    echo "    FEHLER beim Einspielen. Ursprünglichen Zustand wiederherstellen mit:" >&2
    echo "      runuser -u postgres -- psql -c 'DROP DATABASE ${DB_NAME};' -c 'ALTER DATABASE ${failed_db} RENAME TO ${DB_NAME};'" >&2
    return 1
  fi
  echo "    Backup eingespielt. Die DB mit dem Stand nach der Migration bleibt als '${failed_db}'"
  echo "    erhalten (später löschen: runuser -u postgres -- dropdb ${failed_db})."
}

HEALTH_STATE="nicht geprüft"
if [[ "${DRY_RUN}" == "true" ]]; then
  echo "    [DRY_RUN] Health-Check/Rollback übersprungen."
elif [[ "${RESTARTED}" -eq 0 ]]; then
  if systemctl is-active --quiet oxicloud; then HEALTH_STATE="läuft (nicht neu gestartet)"; else HEALTH_STATE="NICHT AKTIV"; fi
  echo "    Kein Neustart in diesem Lauf - Dienst: ${HEALTH_STATE}."
  [[ "${HEALTH_STATE}" == "NICHT AKTIV" ]] && echo "    Bitte prüfen: systemctl status oxicloud / journalctl -u oxicloud -n 50" >&2
else
  echo "    Warte darauf, dass OxiCloud antwortet (bis zu $(( HEALTH_RETRIES * 2 )) s)..."
  if wait_healthy; then
    HEALTH_STATE="OK"
    echo "    Health-Check erfolgreich (http://${HEALTH_CHECK_HOST}:${OXICLOUD_PORT}${HEALTH_CHECK_PATH})."
    if [[ "${NEED_DEPLOY}" -eq 1 ]] || ! release_valid "$(readlink -f "${CURRENT_GOOD_LINK}" 2>/dev/null)"; then
      mark_current_good
    fi
  else
    echo "FEHLER: Dienst antwortet nach ${HEALTH_RETRIES} Versuchen (je 2s) nicht auf Port ${OXICLOUD_PORT}${HEALTH_CHECK_PATH}." >&2
    journalctl -u oxicloud -n 50 --no-pager >&2 || true

    # a) Geänderte Unit? Vorherige wiederherstellen - wenn sie schon das
    #    Release-Format (ab 1.28) nutzt, mit dem neuen Release; stammt sie aus
    #    der Zeit davor (erster Lauf mit 1.28) und wurde nicht migriert, samt
    #    der vorherigen Binary ("current" zeigte auf eine einzelne Datei).
    PREV_UNIT_USABLE=0
    RELINK_TO=""
    if [[ "${UNIT_CHANGED}" -eq 1 && -n "${UNIT_PREV_BACKUP}" ]]; then
      if grep -qxF "ExecStart=${CURRENT_LINK}/oxicloud" "${UNIT_PREV_BACKUP}"; then
        PREV_UNIT_USABLE=1
      elif [[ -f "${CURRENT_REAL}" && -x "${CURRENT_REAL}" && "${MIGRATIONS_APPLIED}" -eq 0 ]]; then
        PREV_UNIT_USABLE=1
        RELINK_TO="${CURRENT_REAL}"
      fi
    fi
    if [[ "${PREV_UNIT_USABLE}" -eq 1 ]]; then
      echo "    Versuche es mit der vorherigen systemd-Unit (${UNIT_PREV_BACKUP})..." >&2
      if [[ -n "${RELINK_TO}" ]]; then
        as_user "${OXICLOUD_USER}" ln -sfn "${RELINK_TO}" "${CURRENT_LINK}"
      fi
      install -m 644 "${UNIT_PREV_BACKUP}" "${UNIT_FILE}"
      systemctl daemon-reload
      systemctl restart oxicloud || true
      if wait_healthy; then
        if [[ -n "${RELINK_TO}" ]]; then
          echo "    Die bisherige Installation läuft wieder (${RELINK_TO})." >&2
          echo "    Das neue Release-Format startet hier nicht - bitte Journal oben prüfen;" >&2
          echo "    häufigste Ursache ist die Härtung: SERVICE_HARDENING=false in ${INSTALL_CONF}." >&2
          ROLLBACK_STATUS="Umstellung auf das 1.28-Release-Format fehlgeschlagen, vorherige Installation wiederhergestellt (Dienst läuft)."
        else
          echo "    Mit der vorherigen Unit läuft der Dienst. Ursache ist die neue Unit:" >&2
          echo "    SERVICE_HARDENING=false setzen bzw. Pfade in SERVICE_EXTRA_RW_PATHS eintragen." >&2
          if [[ "${NEED_DEPLOY}" -eq 1 ]]; then mark_current_good; fi
          ROLLBACK_STATUS="Neue systemd-Unit startet nicht, vorherige Unit wiederhergestellt (Dienst läuft)."
        fi
        exit 1
      fi
      echo "    Auch damit antwortet der Dienst nicht." >&2
      if [[ -z "${RELINK_TO}" ]]; then
        # Für Schritt b) wieder die neue Unit verwenden.
        install -m 644 "${UNIT_NEW_SAVED}" "${UNIT_FILE}"
        systemctl daemon-reload
      else
        ROLLBACK_STATUS="Weder das neue Release noch die vorherige Installation antworten. Manueller Eingriff nötig!"
        echo "    ${ROLLBACK_STATUS}" >&2
        exit 1
      fi
    fi

    # b) Neues Release? Auf current-good zurückrollen.
    GOOD_REAL="$(readlink -f "${CURRENT_GOOD_LINK}" 2>/dev/null || true)"
    if [[ "${NEED_DEPLOY}" -ne 1 ]]; then
      ROLLBACK_STATUS="Dienst antwortet nach Neustart nicht (kein neues Release, kein Rollback-Ziel)."
    elif ! release_valid "${GOOD_REAL}" || [[ "${GOOD_REAL}" == "$(readlink -f "${CURRENT_LINK}")" ]]; then
      echo "    Kein brauchbares 'current-good'-Release als Rollback-Ziel vorhanden." >&2
      ROLLBACK_STATUS="Health-Check fehlgeschlagen, kein Rollback-Ziel. Manueller Eingriff nötig!"
    elif [[ "${MIGRATIONS_APPLIED}" -eq 1 && "${AUTO_RESTORE_DB_ON_ROLLBACK}" != "true" ]]; then
      echo "" >&2
      echo "    In diesem Lauf wurden Migrationen angewendet - das vorige Release startet mit" >&2
      echo "    dem neuen Schema nicht. Ein automatisches Rollback ist abgeschaltet" >&2
      echo "    (AUTO_RESTORE_DB_ON_ROLLBACK=false). Von Hand zurück auf ${GOOD_REAL}:" >&2
      echo "      systemctl stop oxicloud" >&2
      echo "      runuser -u postgres -- psql -c 'ALTER DATABASE ${DB_NAME} RENAME TO ${DB_NAME}_failed;'" >&2
      echo "      runuser -u postgres -- psql -c 'CREATE DATABASE ${DB_NAME} OWNER ${DB_USER};'" >&2
      echo "      gunzip -c ${DB_BACKUP_FILE} | runuser -u postgres -- psql -q -d ${DB_NAME}" >&2
      echo "      ln -sfn ${GOOD_REAL} ${CURRENT_LINK} && systemctl start oxicloud" >&2
      ROLLBACK_STATUS="Health-Check nach Migration fehlgeschlagen; kein automatisches Rollback (AUTO_RESTORE_DB_ON_ROLLBACK=false). Manueller Eingriff nötig!"
    else
      echo "    Rolle zurück auf zuletzt gesundes Release: ${GOOD_REAL}" >&2
      systemctl stop oxicloud || true
      DB_RESTORED=1
      if [[ "${MIGRATIONS_APPLIED}" -eq 1 ]]; then
        echo "    Spiele DB-Backup von vor der Migration ein (${DB_BACKUP_FILE})..." >&2
        restore_db_from_backup "${DB_BACKUP_FILE}" || DB_RESTORED=0
      fi
      if [[ "${DB_RESTORED}" -eq 1 ]]; then
        as_user "${OXICLOUD_USER}" ln -sfn "${GOOD_REAL}" "${CURRENT_LINK}"
        systemctl restart oxicloud || true
        if wait_healthy; then
          echo "    Rollback erfolgreich, Dienst läuft wieder mit ${GOOD_REAL}." >&2
          ROLLBACK_STATUS="Automatisches Rollback auf ${GOOD_REAL} erfolgreich$( [[ ${MIGRATIONS_APPLIED} -eq 1 ]] && echo " (inkl. DB-Rücksicherung)")."
        else
          ROLLBACK_STATUS="Rollback auf ${GOOD_REAL} versucht, aber auch dieses Release antwortet nicht. Manueller Eingriff nötig!"
        fi
      else
        ROLLBACK_STATUS="DB-Rücksicherung fehlgeschlagen, Dienst gestoppt. Manueller Eingriff nötig!"
      fi
    fi
    echo "    ${ROLLBACK_STATUS}" >&2
    exit 1
  fi
fi

# ---- Aufräumen: alte Releases ----------------------------------------------
if [[ "${DRY_RUN}" != "true" && -d "${RELEASES_DIR}" ]]; then
  ACTIVE_RELEASE="$(readlink -f "${CURRENT_LINK}" 2>/dev/null || true)"
  GOOD_RELEASE="$(readlink -f "${CURRENT_GOOD_LINK}" 2>/dev/null || true)"
  if [[ "${KEEP_RELEASES}" -gt 0 ]]; then
    find "${RELEASES_DIR}" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -printf '%T@ %p\n' \
      | sort -rn | tail -n +"$(( KEEP_RELEASES + 1 ))" | cut -d' ' -f2- \
      | while IFS= read -r old_release; do
          [[ "${old_release}" == "${ACTIVE_RELEASE}" || "${old_release}" == "${GOOD_RELEASE}" ]] && continue
          rm -rf "${old_release}"
          echo "    Altes Release entfernt: $(basename "${old_release}")"
        done
  fi
  # Reste abgebrochener Übernahmen
  find "${RELEASES_DIR}" -mindepth 1 -maxdepth 1 -type d -name '.incoming-*' -mmin +60 -exec rm -rf {} + 2>/dev/null || true
  # Einzelne Binaries aus der Zeit vor 1.28: nicht mehr verwendbar, sobald ein
  # gesundes Release im neuen Format existiert.
  if release_valid "${GOOD_RELEASE}"; then
    LEGACY_COUNT="$(find "${RELEASES_DIR}" -maxdepth 1 -type f -name 'oxicloud-*' | wc -l)"
    if [[ "${LEGACY_COUNT}" -gt 0 ]]; then
      find "${RELEASES_DIR}" -maxdepth 1 -type f -name 'oxicloud-*' -delete
      echo "    ${LEGACY_COUNT} Binary(s) im alten Release-Format (vor 1.28) entfernt."
    fi
  fi
fi
rm -f "${UNIT_NEW_SAVED}"
step_note "${HEALTH_STATE}"
step_done

###############################################################################
# Zusammenfassung
###############################################################################
if [[ "${ENV_CREATED}" -eq 1 ]]; then
  ENV_STATE="neu angelegt"
elif [[ "${ENV_CONVERTED}" -eq 1 ]]; then
  ENV_STATE="auf Sprache '${ENV_LANGUAGE}' umgebaut (alle Werte erhalten, geprüft)"
  [[ "${ENV_ADDED_TOTAL}" -gt 0 ]] && ENV_STATE="${ENV_STATE}, ${ENV_ADDED_TOTAL} Variable(n) ergänzt"
elif [[ "${ENV_ADDED_TOTAL}" -gt 0 ]]; then
  ENV_STATE="${ENV_ADDED_TOTAL} neue Variable(n) ergänzt"
  [[ "${ENV_ADDED_UNTRANSLATED}" -gt 0 ]] && ENV_STATE="${ENV_STATE}, davon ${ENV_ADDED_UNTRANSLATED} noch nicht übersetzt"
elif [[ -z "${ENV_TEMPLATE}" ]]; then
  ENV_STATE="nicht abgeglichen (keine Vorlage gefunden)"
else
  ENV_STATE="keine Änderungen erforderlich (vollständig)"
fi
[[ "${DRY_RUN}" == "true" ]] && ENV_STATE="${ENV_STATE} [DRY_RUN]"

if [[ "${DRY_RUN}" == "true" ]]; then
  RESULT_LINE="DRY_RUN - es wurde nichts verändert"
elif [[ "${NEED_DEPLOY}" -eq 1 ]]; then
  RESULT_LINE="OxiCloud wurde aktualisiert und läuft"
elif [[ "${RESTARTED}" -eq 1 ]]; then
  RESULT_LINE="OxiCloud wurde neu gestartet (Konfiguration geändert) und läuft"
else
  RESULT_LINE="Keine Änderungen - OxiCloud läuft unverändert"
fi

echo ""
echo "======================================================================"
echo " ${RESULT_LINE}"
echo " (Script-Version ${SCRIPT_VERSION}, Gesamtdauer $(fmt_dur $(( $(date +%s) - RUN_START ))))"
echo ""
# Fix (1.30): öffentliche Adresse bzw. die Adresse, auf der OxiCloud wirklich lauscht.
if [[ -n "${EFF_BASE_URL}" ]]; then
  SUMMARY_URL="${EFF_BASE_URL}"
elif [[ "${LISTEN_SCOPE}" == "local" ]]; then
  SUMMARY_URL="http://${HEALTH_CHECK_HOST}:${OXICLOUD_PORT} (nur lokal)"
elif [[ "${LISTEN_SCOPE}" == "ip" ]]; then
  SUMMARY_URL="http://${HEALTH_CHECK_HOST}:${OXICLOUD_PORT}"
else
  SUMMARY_URL="http://$(hostname -I 2>/dev/null | awk '{print $1}'):${OXICLOUD_PORT}"
fi
echo " URL:               ${SUMMARY_URL}"
echo " Aktives Release:   $( [[ -e "${CURRENT_LINK}" ]] && readlink -f "${CURRENT_LINK}" || echo "noch keins")"
echo " Zuletzt gesund:    $( [[ -e "${CURRENT_GOOD_LINK}" ]] && readlink -f "${CURRENT_GOOD_LINK}" || echo "noch keins")"
echo " OxiCloud-Version:  $( [[ -z "${OXICLOUD_VERSION_PIN}" ]] && echo "main-Branch (${NEW_REV:0:8})" || echo "${TARGET_REF} (${NEW_REV:0:8})" )"
echo " Einstellungen:     ${INSTALL_CONF}"
echo " OxiCloud-.env:     ${CONFIG_DIR}/.env - ${ENV_STATE}"
echo " .env-Sprache:      $( [[ -n "${ENV_LANG_TEMPLATE}" ]] && echo "${ENV_LANGUAGE} (Vorlage $(basename "${ENV_LANG_TEMPLATE}"))" || echo "nicht verwaltet (ENV_LANGUAGE leer)" )"
echo " Plugins:           $( [[ "${ENABLE_PLUGINS}" == "true" ]] && echo "aktiviert (--features plugins)" || echo "deaktiviert (Standard)" )"
echo " Lauscht auf:       ${EFF_HOST_PLAIN:-127.0.0.1}:${OXICLOUD_PORT}"
echo " Öffentliche URL:   ${EFF_BASE_URL:-NICHT GESETZT}"
echo " Reverse Proxy:     $( [[ -n "${REVERSE_PROXY_IPS}" ]] && echo "${REVERSE_PROXY_IPS} (vertraut: ${PROXY_CIDRS_CSV})" || echo "keiner eingetragen" )"
echo " Port-Schutz:       ${PORT_GUARD_STATE}"
echo " Storage-Pfad:      ${STORAGE_DIR}"
if systemctl is-enabled --quiet oxicloud-envedit.service 2>/dev/null; then
  ENVEDIT_PORT="$(sed -n 's/.*"listen_port"[[:space:]]*:[[:space:]]*\([0-9]*\).*/\1/p' /etc/oxicloud-envedit/config.json 2>/dev/null | head -1)"
  ENVEDIT_SCHEME="https"
  grep -qE '"tls"[[:space:]]*:[[:space:]]*false' /etc/oxicloud-envedit/config.json 2>/dev/null && ENVEDIT_SCHEME="http"
  echo " .env-Editor:       ${ENVEDIT_SCHEME}://$(hostname -I 2>/dev/null | awk '{print $1}'):${ENVEDIT_PORT:-8095} ($(systemctl is-active oxicloud-envedit 2>/dev/null))"
fi
echo " Datenbank:         ${DB_NAME} (User: ${DB_USER}; Passwort in ${DB_PASS_FILE}, nur root)"
echo " DB-Backups:        ${DB_BACKUP_DIR}$( [[ -n "${DB_BACKUP_FILE}" ]] && echo " (neu: $(basename "${DB_BACKUP_FILE}"))")"
echo " Rust:              ${NEW_RUST_VERSION}$( [[ -n "${RUST_VERSION_PIN}" ]] && echo " (gepinnt)")"
[[ -n "${LATEST_LTS_MAJOR}" ]] && echo " Node.js:           ${LATEST_LTS_MAJOR}.x$( [[ -n "${NODE_VERSION_PIN}" ]] && echo " (gepinnt)")"
echo ""
echo " Service-Status:    systemctl status oxicloud"
echo " Logs (Service):    journalctl -u oxicloud -f"
echo " Logs (Script):     ${LOG_FILE}"
echo ""
echo " Zeiten:"
printf '   %s\n' "${STEP_SUMMARY[@]}"
echo "======================================================================"

if [[ "${CONF_STATE}" == "neu angelegt" ]]; then
  echo ""
  echo "Hinweis: ${INSTALL_CONF} wurde aus dem Konfigurationsblock dieses Scripts angelegt."
  echo "         Einstellungen ab jetzt DORT ändern. Falls du im alten Script eigene Werte"
  echo "         hattest:  sudo bash ${SCRIPT_PATH} --import-config /pfad/zum/alten/script"
fi
if [[ ${#NET_WARNINGS[@]} -gt 0 ]]; then
  echo ""
  echo "Netzwerk/Reverse Proxy - bitte prüfen:"
  for w in "${NET_WARNINGS[@]}"; do
    echo "  - ${w}" | fold -s -w 90 | sed '2,$s/^/    /'
  done
fi
if [[ -n "${CONF_ADDED}" ]]; then
  echo ""
  echo "Hinweis: Neue Einstellungen in ${INSTALL_CONF} (mit Standardwert): ${CONF_ADDED}"
fi
if [[ "${ENV_CONVERT_FAILED}" -eq 1 ]]; then
  echo ""
  echo "Hinweis: Der Umbau der .env auf '${ENV_LANGUAGE}' wurde abgebrochen (Werte wären verändert"
  echo "         worden). Details weiter oben im Lauf bzw. im Log."
fi
if [[ -n "${ENV_LANG_TEMPLATE}" && "${ENV_LANG_TEMPLATE}" != "${ENV_TEMPLATE}" ]]; then
  ENV_UNTRANSLATED_COUNT="$(wc -w <<< "${ENV_UNTRANSLATED_KEYS}")"
  if [[ "${ENV_UNTRANSLATED_COUNT}" -gt 0 || "${ENV_TEMPLATE_CHANGED}" -eq 1 ]]; then
    echo ""
    if [[ "${ENV_TEMPLATE_CHANGED}" -eq 1 ]]; then
      echo "Hinweis: $(basename "${ENV_TEMPLATE}") im OxiCloud-Repository hat sich seit dem letzten Lauf geändert."
    else
      echo "Hinweis: Die Übersetzung $(basename "${ENV_LANG_TEMPLATE}") ist nicht auf dem Stand des Repositorys."
    fi
    if [[ "${ENV_UNTRANSLATED_COUNT}" -gt 0 ]]; then
      echo "         ${ENV_UNTRANSLATED_COUNT} Variable(n) sind in $(basename "${ENV_LANG_TEMPLATE}") noch nicht übersetzt:"
      printf '%s\n' ${ENV_UNTRANSLATED_KEYS} | head -n 10 | sed 's/^/           /'
      [[ "${ENV_UNTRANSLATED_COUNT}" -gt 10 ]] && echo "           … und $(( ENV_UNTRANSLATED_COUNT - 10 )) weitere"
    else
      echo "         Alle Variablen sind übersetzt, aber Erklärungstexte können sich geändert haben."
    fi
    echo "         Empfehlung: die aktuelle Vorlage übersetzen lassen"
    echo "           ${ENV_TEMPLATE}"
    echo "         und die Übersetzung ablegen als"
    echo "           ${ENV_LANG_TEMPLATE}"
    echo "         Bis dahin werden neue Variablen mit englischem Text ergänzt."
  fi
fi
if [[ "${LOG_HAD_DB_PASSWORD}" -eq 1 ]]; then
  echo ""
  echo "SICHERHEIT: Ältere Einträge in ${LOG_FILE}* enthalten das DB-Passwort im"
  echo "         Klartext (Ausgabe bis Script-Version 1.26). Die Log-Dateien sind jetzt nur"
  echo "         noch für root lesbar. Empfehlung: Log-Zeilen entfernen und Passwort erneuern:"
  echo "           sed -Ei '/^ DB-Passwort: +[0-9a-f]{32}\$/d' ${LOG_FILE}; rm -f ${LOG_FILE}.*"
  echo "           rm ${DB_PASS_FILE} && sudo bash ${SCRIPT_PATH}   (erzeugt ein neues Passwort)"
fi
if [[ -n "${UPDATE_AVAILABLE_VERSION}" ]]; then
  echo ""
  echo "Hinweis: Für install-oxicloud.sh liegt auf GitHub eine neuere Version vor"
  echo "         (lokal: ${SCRIPT_VERSION}, dort auf '${UPDATE_CHECK_BRANCH}': ${UPDATE_AVAILABLE_VERSION})."
  echo "         https://github.com/${UPDATE_CHECK_REPO}"
fi

if [[ "${NEED_BUILD}" -eq 1 && "${DRY_RUN}" != "true" ]]; then
  echo ""
  echo "Hinweis: Der Build ist abgeschlossen. Falls du CPU/RAM für den Build hochgesetzt"
  echo "hattest, kannst du sie für den Betrieb wieder zurückstellen (ca. 2 CPU / 3 GB RAM)."
fi
