##### AI-Assisted Network Lab - VLAN 21 PostgreSQL Server

###### Purpose
Dedicated PostgreSQL database VM in VLAN 21 for the VLAN 20 FastAPI application. Separating application and database tiers enables least-privilege access, observable dependencies, and controlled AIOps failure/recovery experiments.

###### Network
- Hostname: `ubuntu-db` (`ubuntu-db.lab.local`)
- OS: Ubuntu Server 26.04.1 LTS (Resolute)
- VLAN 21 interface: `ens19`, `10.0.21.50/24`; MAC `bc:24:11:78:5e:bc`
- Campus default gateway: `10.0.21.1` via `ens19`
- Secondary/home interface: `ens18`, `192.168.0.175/24`
- Internal DNS: `10.0.30.50`; search domain `lab.local`
- NTP: `ubuntu-mgmt.lab.local` (`10.0.30.50`) via Chrony, source selected (`^*`)
- Netplan: `/etc/netplan/00-installer-config.yaml`
- Proxmox VM ID: 108; `net1` connected to `vmbr5` with firewall enabled

###### Switching and routing
- `ubuntu-db ens19` -> `access-3 Gi0/0`: access VLAN 21 (`DATABASE`), PortFast edge
- `access-3 Gi0/1` -> `dist-2 Gi1/3`: 802.1Q trunk, VLAN 21
- `access-3 Gi0/2` -> `mgmt-2 Gi1/3`: access VLAN 30
- `access-3` management: `10.0.30.13/24`, static default route via `10.0.30.1`; SSH and Ansible verified
- VLAN 21 SVIs: `dist-1 10.0.21.2/24`, `dist-2 10.0.21.3/24`; HSRP virtual gateway `10.0.21.1`
- HSRP: `dist-2` active (priority 110), `dist-1` standby (priority 100)
- PVST priority: `dist-2` 4096, `dist-1` 8192
- OSPF process 1, area 0 on both VLAN 21 SVIs; passive (no hellos); local connected routes verified
- VLAN 21 carried across the distribution Port-channel1; relevant configurations saved
- `ubuntu-db` -> VLAN 21 gateway, VLAN 20 application host, and internal DNS resolution verified
- `ubuntu-mgmt` return route added: `10.0.21.0/24 via 10.0.30.1 dev ens19`; home default route remains via `192.168.0.1`
- Root cause of initial VLAN 21 ARP failure: new EVE-NG `eth5` was down and not attached to `pnet5` after adding Proxmox `net5` on `vmbr5`. Runtime attachment restored connectivity; persistence after reboot has not been tested.

###### PostgreSQL service
- PostgreSQL: **18.7**, Ubuntu package `postgresql-18` (`18.7-0ubuntu0.26.04.1`)
- Cluster: `18/main`, online; service `postgresql@18-main`
- Port: TCP/5432; listens on `127.0.0.1` and `10.0.21.50`, **not** on home interface `192.168.0.175`
- Data directory: `/var/lib/postgresql/18/main`
- Log file: `/var/log/postgresql/postgresql-18-main.log`
- Configuration: `/etc/postgresql/18/main/postgresql.conf` and `pg_hba.conf`
- Local PostgreSQL access and `SELECT version()` verified
- Initial root filesystem: 19 GB, approximately 13 GB available before installation; no separate database volume
- Python adapter: `python3-psycopg2` 2.9.11; `acl` installed to support Ansible `become_user: postgres`
- TLS review: PostgreSQL `ssl=on`; configured certificate `/etc/ssl/certs/ssl-cert-snakeoil.pem`, key `/etc/ssl/private/ssl-cert-snakeoil.key`, no CA file configured. An application-style Psycopg connection from `ubuntu-server`, using the service database environment, confirmed `pg_stat_ssl`: `ssl=true`, `TLSv1.3`, `TLS_AES_256_GCM_SHA384`. No `PGSSLMODE` was set in `/etc/lab-api/database.env`; the default `prefer` permits  plaintext fallback and does not verify server identity. Accepted for the isolated lab; trusted CA plus `verify-full` is future hardening, not implemented.

###### Database and authentication
- Database: `labdb`, UTF8, owned by `postgres`
- Application role: `lab_api`, login enabled, no elevated role attributes
- Application password: stored in encrypted `inventory/group_vars/all/vault.yml` as `vault_postgresql_app_password`; **never commit plaintext or print the secret**
- Host authentication rule: `host labdb lab_api 10.0.20.50/32 scram-sha-256`
- Existing local peer and loopback SCRAM rules preserved; `pg_hba_file_rules` showed no parsing errors
- `lab_api` has explicit `CONNECT` on `labdb`; default `PUBLIC` database privileges (`CONNECT`, `TEMPORARY`) revoked
- Verified database ACL: `postgres=CTc/postgres`, `lab_api=c/postgres`; no `PUBLIC` entry
- Actual remote login verified from `ubuntu-server` (`10.0.20.50`) using `psql -h ubuntu-db.lab.local -U lab_api -d labdb -W -c "SELECT current_user, current_database();"`
- Password issue resolved: an initial unquoted YAML value beginning with `#` was treated as a comment, leaving `lab_api` without a password. Quoting/correcting the Vault value and rerunning Ansible fixed authentication.
- `telemetry` schema and `telemetry.events` table created through Ansible; application role has only the privileges needed for telemetry operations.

###### PostgreSQL logging and disk monitoring
- PostgreSQL logs locally to `/var/log/postgresql/postgresql-18-main.log` (`postgres:adm`, mode `0640`); `logging_collector=off`, `log_destination=stderr` under the existing Ubuntu cluster logging arrangement.
- `log_min_messages=warning` retained; `log_min_error_statement=panic` applied via `configure_postgresql.yml` and reload, then verified in `pg_settings`. This reduces SQL statement exposure for ordinary errors; error messages/details can still contain sensitive values.
- Local PostgreSQL logrotate policy `/etc/logrotate.d/postgresql-common`: weekly, `rotate 10`, `copytruncate`, `delaycompress`, `compress`. Existing policy preserved.
- Selective forwarding deployed by `configure-postgresql-rsyslog.yml` using `templates/linux/50-postgresql-forwarding.conf.j2`: rsyslog `imfile` reads the PostgreSQL log and forwards only recognized startup/shutdown lifecycle phrases as normalized `database_lifecycle_event`, not raw PostgreSQL lines or routine checkpoints.
- Forwarding destination: `ubuntu-mgmt` (`10.0.30.50`, UDP/514); central output `/var/log/network/ubuntu-db.log`. The actual `imfile` path was verified with a synthetic PostgreSQL `RAISE LOG` event, which arrived centrally at 2026-12-28 13:16 UTC. A separate `logger` test verified the syslog forwarding rule.
- `syslog` runs with supplementary group `adm`; direct reading of the PostgreSQL log was verified without changing permissions. The `test -r` check returned nonzero despite a successful direct read; no permissions were loosened.
- Disk monitor: `/usr/local/bin/lab-disk-monitor.sh`, managed by `configure-disk-monitor.yml`; `lab-disk-monitor.service` and `lab-disk-monitor.timer` run a check every five minutes. It checks `/` and emits JSON schema v1.0 only on state changes (`healthy` <75%, `warning` 75–89%, `critical` >=90%). State persists at `/var/lib/lab-disk-monitor/state`.
- Initial disk-monitor execution verified `healthy` at 29% usage; timer scheduling, state persistence, and centralized forwarding of a **synthetic** warning JSON event were verified. Actual disk-pressure transitions have **not** been tested.
- Disk baseline: root filesystem 19 GB, 5.1 GB used, 13 GB available; PostgreSQL data 64 MB and local logs 48 KB. Data and logs share `/`, so free-space monitoring is important.
- Central logrotate policy `/etc/logrotate.d/network`: daily, `rotate 7`, compression with `delaycompress`, dated archives in `/var/log/network/archive`, file mode `0640` (`syslog:adm`), and rsyslog HUP after rotation. Existing archives and permissions verified; `ubuntu-db` has not yet undergone its first daily central rotation.
- The PostgreSQL rsyslog and disk-monitor playbooks both passed post-deployment `--check --diff` with `changed=0`; check-mode convergence does not replace a second live-run test.
- Limitations: UDP/514 has no guaranteed delivery or transport encryption; lifecycle forwarding currently uses one generic event name. Disk-monitor events are locally generated and forwarded but are not yet inserted into PostgreSQL telemetry.
- FastAPI database diagnostics: `/api/db/health` emits structured `database_health_check` JSON through central rsyslog to `/var/log/network/ubuntu-server.log`, including `status`, `error_category`, `exception_type`, `sqlstate`, and `duration_ms`. Healthy check returned HTTP 200 and a centrally recorded success event with null exception metadata (294.65 ms). Raw exception messages and credentials are not included in these events.
- Controlled ACL-deny observation: On `dist-2`, temporary sequence 5 (`deny tcp host 10.0.20.50 host 10.0.21.50 eq 5432`) was inserted ahead of the normal permit, then removed using `playbooks/ios/experiment_vlan21_postgresql_acl.yml`. API returned HTTP 503 during the test and HTTP 200 after restoration. The failure event recorded `OperationalError`, `sqlstate=null`, `duration_ms=86.56`, categorized as `database_error` at that time. The original ACL sequences 10/20/30 were verified restored; the event does not establish a specific network failure mechanism.
- Timeout investigation: An isolated Psycopg attempt to `192.0.2.1:5432` with `connect_timeout=3` raised `ConnectionTimeout` with no SQLSTATE after 3.0 s. The deployed classifier now explicitly maps `psycopg.errors.ConnectionTimeout` to `connection_timeout` and uses `connection_error` as a generic `OperationalError` fallback. Direct synthetic classifier test returned `connection_timeout`. An end-to-end FastAPI timeout event was **not** tested.

###### PostgreSQL backup and restore
- Scope: automated **logical backup of `labdb` only**; cluster-wide roles are deliberately excluded for this lab. `lab_api` and privileges are managed through Ansible/Vault. Manual Proxmox VM backups remain a separate recovery layer.
- Backup location: `/var/backups/postgresql/` on `ubuntu-db` (same VM/root filesystem, not independent disaster-recovery storage); directory owned by `postgres:postgres`, mode `0700`; backup files mode `0600`.
- Backup script: `/usr/local/bin/lab-postgresql-backup.sh` (`scripts/linux/lab-postgresql-backup.sh` in Git), run as `postgres` by `lab-postgresql-backup.service`. Uses `pg_dump --format=custom` for `labdb`, checks the archive with `pg_restore --list`, then atomically publishes the `.dump` file; incomplete temporary files are removed. Retains the **7 newest successful** named archives (retention logic configured, not yet exercised over seven backups).
- Schedule: `lab-postgresql-backup.timer`, daily at **03:00 UTC** on this VM; `Persistent=true` catches up one missed run when the VM is started after downtime. Timer verified `enabled` and `active`; future scheduled execution and missed-run catch-up have not yet been observed.
- Deployment: `ansible/playbooks/linux/configure-postgresql-backup.yml`; script syntax and `pg_dump`/`pg_restore` availability checked; post-deployment `--check --diff` returned `changed=0`, `failed=0`.
- Controlled systemd execution verified on **2026-12-29 10:10:54 UTC** (`status=0/SUCCESS`), creating `/var/backups/postgresql/labdb-20261229T101054Z.dump` (93 KB, `postgres:postgres`, `0600`). The initial `Result=success` without execution timestamps did **not** mean a backup had run; verify an actual invocation and artifact.
- Restore test: `pg_restore --exit-on-error` of the automated archive into isolated `labdb_automated_restore_test` succeeded. **9,322 rows** recovered; maximum event ID **9322**, identity sequence `last_value=9322`, `is_called=true`; latest restored event **2026-12-29 10:10:51 UTC**. Production `labdb` was untouched.
- An earlier manual custom-format dump was also restored successfully into `labdb_restore_test` (7,900 rows). Both temporary restore databases were subsequently dropped and a query confirmed only `labdb` remained. The automated backup file was retained.
- Limitations: `pg_restore --list` is an archive-structure check, not a restore test. The automated archive was actually restored once, but routine restore testing is not scheduled. Local-only backups do not protect against loss of the VM/disk; no role/global backup is included by design.

###### DNS and time synchronization
- DNS record managed by `ansible/vars/dns_hosts.yml` and `ansible/playbooks/linux/add_dns_hosts.yml`
- Verified: `ubuntu-db.lab.local -> 10.0.21.50`; `ubuntu-mgmt.lab.local -> 10.0.30.50`
- Chrony source: `/etc/chrony/sources.d/lab-ntp.sources`, `server 10.0.30.50 iburst`
- Existing Ubuntu pool source preserved with `.disabled` suffix
- NTP playbook: `ansible/playbooks/linux/configure_ntp.yml`, limited to `ubuntu-db` during rollout
- Chrony selected internal source (`^*`); NTP playbook check-mode rerun yielded `changed=0`

###### Ansible management
- Inventory host: `ubuntu-db`, in group `vlan21_servers`; FQDN `ubuntu-db.lab.local`
- SSH and sudo escalation verified for `zolcs`; `become_user: postgres` verified after installing `acl`
- Existing inherited become password overridden where needed with `-e ansible_become_password=`
- Non-secret variables: `inventory/group_vars/vlan21_servers/main.yml`
- Encrypted secret: `inventory/group_vars/all/vault.yml`
- Playbooks:
  - `ansible/playbooks/linux/install_postgresql.yml` (PostgreSQL 18, psycopg2, ACL)
  - `ansible/playbooks/linux/configure_postgresql.yml` (listeners and host authentication)
  - `ansible/playbooks/linux/configure_postgresql_database.yml` (role, database, CONNECT grant, PUBLIC revocation)
  - `ansible/playbooks/linux/install_postgresql_client.yml` (client on VLAN 20)
  - `ansible/playbooks/linux/configure-postgresql-rsyslog.yml` (selective PostgreSQL lifecycle and disk-monitor forwarding)
  - `ansible/playbooks/linux/configure-disk-monitor.yml` (disk monitor script, systemd service/timer)
  - `ansible/playbooks/linux/configure-postgresql-backup.yml` (backup script, restricted directory, systemd service/timer)
  - `ansible/playbooks/ios/configure_vlan21_distribution.yml`
  - `ansible/playbooks/ios/access/configure_vlan21.yml`
- PostgreSQL client 18.7 installed on `ubuntu-server` through Ansible
- Configuration changes were reviewed with `--check --diff`; actual deployment and targeted verification completed
- Temporary forced PostgreSQL restart task was used for initial activation and should be removed if still present
- Database privilege grant task was skipped in initial check mode because `labdb` did not yet exist; actual grant succeeded
- FastAPI Ansible verification: `playbooks/linux/deploy-fastapi.yml` deployed the diagnostic metadata, `OperationalError` fallback, and explicit `ConnectionTimeout` classification in separate reviewed changes. Each deployment passed its existing health/status assertions; the final `--check --diff` returned `changed=0`, `failed=0`. Client `GET /api/db/health` returned HTTP 200 after deployment.

###### Useful commands

**Network and DNS**
```bash
ip -br addr
ip route
ip route get 10.0.20.50
resolvectl query ubuntu-db.lab.local
resolvectl query ubuntu-mgmt.lab.local
ping -c 4 10.0.21.1
```

**Time synchronization**
```bash
timedatectl
chronyc sources -v
chronyc tracking
```

**PostgreSQL**
```bash
pg_lsclusters
sudo ss -ltnp | grep 5432
sudo -u postgres psql -c 'SELECT version();'
sudo -u postgres psql -c '\l labdb'
sudo -u postgres psql -c '\du lab_api'
sudo -u postgres psql -d labdb -c "SELECT has_database_privilege('lab_api', 'labdb', 'CONNECT');"
sudo -u postgres psql -c "SELECT line_number, type, database, user_name, address, auth_method, error FROM pg_hba_file_rules;"
```

**From ubuntu-server (password prompted, not embedded)**
```bash
nc -vz ubuntu-db.lab.local 5432
psql -h ubuntu-db.lab.local -U lab_api -d labdb -W -c 'SELECT current_user, current_database();'
```

**Ansible (from the ansible/ project directory)**
```bash
ansible-inventory --graph
ansible-playbook playbooks/linux/configure_ntp.yml --limit ubuntu-db -e ansible_become_password= --check --diff
ansible-playbook playbooks/linux/configure_postgresql.yml -e ansible_become_password= --check --diff
ansible-playbook playbooks/linux/configure_postgresql_database.yml -e ansible_become_password= --check --diff
```

**Logging and monitoring checks (on the respective hosts)**
```bash
sudo -u postgres psql -X -c "SHOW log_min_error_statement;"
sudo tail -n 20 /var/log/postgresql/postgresql-18-main.log
systemctl list-timers --all lab-disk-monitor.timer
sudo journalctl -t lab-disk-monitor -n 10 --no-pager
sudo cat /var/lib/lab-disk-monitor/state
# On ubuntu-mgmt:
sudo tail -n 10 /var/log/network/ubuntu-db.log
sudo ls -lh /var/log/network/archive | tail
# From ansible/ on ubuntu-automation:
ansible-playbook playbooks/linux/configure-postgresql-rsyslog.yml -e ansible_become_password= --check --diff
ansible-playbook playbooks/linux/configure-disk-monitor.yml -e ansible_become_password= --check --diff
```

**PostgreSQL backup checks (on `ubuntu-db`)**
```bash
systemctl list-timers --all lab-postgresql-backup.timer
systemctl is-enabled lab-postgresql-backup.timer
systemctl is-active lab-postgresql-backup.timer
sudo systemctl status lab-postgresql-backup.service --no-pager
sudo ls -lh /var/backups/postgresql/
sudo -u postgres pg_restore --list /var/backups/postgresql/labdb-20261229T101054Z.dump | head -n 20
# Controlled on-demand run, when needed:
sudo systemctl start lab-postgresql-backup.service
# From ansible/ on ubuntu-automation:
ansible-playbook playbooks/linux/configure-postgresql-backup.yml -e ansible_become_password= --check --diff
```

###### Status

**Completed / verified**
- [x] Ubuntu VM installed with VLAN 21 and home-network interfaces
- [x] VLAN 21 access-switch and distribution-layer configuration deployed and saved
- [x] VLAN 21 HSRP active/standby, SVI, trunk, and passive OSPF interface verified
- [x] EVE-NG `eth5`/`pnet5` runtime bridge path corrected; gateway ping successful
- [x] VLAN 20 application host reachable from database VM
- [x] Management server return route to VLAN 21 added
- [x] Internal DNS record deployed and resolution verified
- [x] Chrony synchronized with internal NTP source; NTP playbook idempotent
- [x] Ansible inventory, SSH, sudo, and postgres-user escalation verified
- [x] PostgreSQL 18.7 installed; cluster online and local SQL verified
- [x] PostgreSQL listening restricted to localhost and VLAN 21 address
- [x] Application-specific SCRAM authentication rule parsed successfully
- [x] `labdb` and `lab_api` created through Ansible with encrypted password
- [x] `PUBLIC` database CONNECT/TEMPORARY privileges revoked; `lab_api` CONNECT retained
- [x] Remote `lab_api` authentication and SQL query from VLAN 20 verified
- [x] Enforce and verify least-privilege network/host firewall policy for TCP/5432 (allow `10.0.20.50` only; test denied sources)
- [x] Confirm the EVE-NG `eth5` to `pnet5` connection persists after a controlled reboot
- [x] Confirm VLAN 21 OSPF prefix is learned by the core routers (local interface participation already verified)
- [x] Bring `ubuntu-mgmt` Netplan route modification into Git/Ansible to prevent drift
- [x] Remove temporary forced PostgreSQL restart task, if still present; confirm configuration playbook idempotency
- [x] Configure FastAPI database connection settings, secrets, timeouts, and driver via Ansible; preserve existing endpoints
- [x] Define first useful database-backed FastAPI feature and necessary schema/table privileges
- [x] API-key-protected telemetry POST/GET integrated with FastAPI; API key managed through Ansible Vault
- [x] Authenticated HTTPS telemetry from `client-01` and `client-02` verified in PostgreSQL (`telemetry.events`)
- [x] Central rsyslog forwarding from both clients verified after deployment; JSON schema v1.0 preserved
- [x] Both client traffic-generator deployment playbooks verified with `--check --diff`: `changed=0`, `failed=0`
- [x] Verify failed/unauthorized database-backed API requests from VLAN 10 through Nginx
- [x] Configure PostgreSQL logging, selective forwarding to central rsyslog, retention, and disk monitoring without leaking secrets
- [x] Define backup schedule, storage location, and **test a restore**
- [x] Establish healthy telemetry baseline and controlled reversible failure scenarios (service down, ACL deny, timeout, authentication failure)
- [x] Review TLS requirements for application-to-database connections
- [x] Verify central FastAPI database-health JSON with exception metadata and duration; test reversible PostgreSQL ACL denial and recovery, and confirm the original ACL is restored.
- [x] Reproduce a 3-second Psycopg timeout independently; deploy and directly test `ConnectionTimeout` classification; verify FastAPI Ansible idempotency (`changed=0`, `failed=0`).
- [x] Verify application-style PostgreSQL connection uses TLS 1.3 and document the lack of certificate identity verification.

**Planned / pending**

- [ ] Optional future hardening: enforce PostgreSQL server identity verification with a trusted CA and `sslmode=verify-full` (current `prefer` mode allows plaintext fallback).
- [ ] Optional end-to-end verification: observe `connection_timeout` in an actual FastAPI health-check failure event; only the isolated Psycopg timeout and direct classifier behavior were tested.

- [ ] Integrate future VLAN 210 monitoring/telemetry VM when deployed

Status reflects observed and reported work in this VLAN 21 configuration conversation through 30 December 2026. Pending items are not marked complete.
