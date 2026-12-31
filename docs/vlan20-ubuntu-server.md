#### AI-Assisted Network Lab - Ubuntu Application Server

##### Purpose

Application server for VLAN 20. Provides predictable internal HTTP and API traffic for VLAN 10 clients, supporting network monitoring, telemetry, troubleshooting, and future AI-assisted diagnostics.

##### Network

- Hostname: `ubuntu-server`
- OS: Ubuntu Server 26.04.1 LTS
- VLAN 20 interface: `ens19`, `10.0.20.50/24`
- Default gateway: `10.0.20.1` via `ens19`
- Secondary/home interface: `ens18`, `192.168.0.170/24`
- Internal DNS: `10.0.30.50` on `ens19`
- DNS search domain: `lab.local`
- NTP: `ubuntu-mgmt.lab.local` (`10.0.30.50`), synchronized through Chrony
- No DNS server configured on `ens18`

##### Application services

**Nginx**
- Version verified: `1.28.3 (Ubuntu)`
- Enabled and running as `nginx.service`, TCP port `80` (IPv4 and IPv6)
- Default site: `/etc/nginx/sites-available/default`, enabled through `/etc/nginx/sites-enabled/default`
- Document root: `/var/www/html`; serves static content using `try_files`
- No reverse proxy configured in the examined default site
- Access logs: `/var/log/nginx/access.log`; errors: `/var/log/nginx/error.log`
- Local access-log rotation and compression observed

**FastAPI / Uvicorn**
- Application: `/opt/lab-api/main.py`
- Python virtual environment: `/opt/lab-api/venv/`
- systemd unit: `/etc/systemd/system/lab-api.service`
- Startup: `/opt/lab-api/venv/bin/uvicorn main:app --host 0.0.0.0 --port 8000`
- Service: `lab-api.service`, active; `Restart=on-failure`, `RestartSec=5`
- Currently runs as `root` (no `User=` setting in the unit)
- `GET /api/health`: returns `{"status":"healthy"}`
- `GET /api/status`: returns status, hostname, and UTC timestamp
- HTTP access events are logged to the systemd journal and local `/var/log/syslog` as `uvicorn` messages
- Health endpoint confirms HTTP application responsiveness, not downstream dependency health

**Other listening services**
- `iperf3` observed listening on TCP/5201; configuration audit pending
- SSH on TCP/22

##### Current FastAPI Architecture

| Component | Location |
|---|---|
| Application source | `ansible/applications/lab-api/main.py` |
| Deployment playbook | `ansible/playbooks/linux/deploy-fastapi.yml` |
| systemd template | `ansible/templates/linux/lab-api.service.j2` |
| Running application | `/opt/lab-api/main.py` |
| Runtime account | `lab-api` |
| Runtime environment | `/opt/lab-api/venv` |

##### DNS and time synchronization

- Netplan: `/etc/netplan/00-installer-config.yaml`
- Ansible Netplan template: `ansible/templates/linux/netplan-ubuntu-server-config.yaml.j2`
- Ansible DNS playbook: `ansible/playbooks/linux/configure_dns.yml`
- Chrony source: `/etc/chrony/sources.d/lab-ntp.sources`
- Source entry: `server 10.0.30.50 iburst`
- Ansible Chrony template: `ansible/templates/linux/chrony-client.conf.j2`
- Ansible NTP playbook: `ansible/playbooks/linux/configure_ntp.yml`
- Original Ubuntu NTP pool source preserved with `.disabled` suffix
- Internal and external DNS queries tested; Chrony selected the internal NTP source (`^*`)

##### Centralized logging

- Central receiver: `ubuntu-mgmt`, `10.0.30.50`, UDP/514
- Local rsyslog config: `/etc/rsyslog.d/50-lab-server-forwarding.conf`
- Ansible template: `ansible/templates/linux/50-lab-server-forwarding.conf.j2`
- Ansible playbook: `ansible/playbooks/linux/configure-server-rsyslog.yml`
- Selective forwarding: `nginx-access`, `nginx-error`, and `uvicorn`
- Nginx files monitored using rsyslog `imfile`; Uvicorn messages forwarded from existing local syslog flow
- Central destination: `/var/log/network/ubuntu-server.log`
- Verified central entries for Nginx access and Uvicorn requests from both VLAN 10 clients, including a file download
- Nginx error forwarding configured, but no error event observed during verification
- Central logrotate policy: `/etc/logrotate.d/network`, matching `/var/log/network/*.log`
- Policy: daily, 7 rotations, compression with `delaycompress`, dated archives under `/var/log/network/archive`
- `logrotate -d` confirmed `ubuntu-server.log` is covered; actual archive creation for this file was not independently checked

##### Ansible management

- Inventory group: `vlan20_servers`
- Inventory host: `ubuntu-server`
- Ansible SSH and sudo escalation verified for lab user `zolcs`
- Existing global become-password setting is overridden during passwordless-sudo runs with `-e ansible_become_password=`
- DNS, NTP, and rsyslog forwarding deployed using Ansible
- Prefer `--check --diff`, validation, and handlers for future changes

##### Useful commands

Network and DNS:

```bash
ip -br addr
ip route
resolvectl status
resolvectl query ubuntu-mgmt.lab.local
resolvectl query google.com
```

Time synchronization:

```bash
timedatectl status
systemctl status chrony
chronyc sources -v
chronyc tracking
```

Application checks:

```bash
systemctl status nginx
sudo nginx -t
systemctl status lab-api.service
systemctl cat lab-api.service
curl -I http://10.0.20.50
curl http://10.0.20.50:8000/api/health
curl http://10.0.20.50:8000/api/status
sudo ss -tlnp
```

Logging:

```bash
sudo tail -n 20 /var/log/nginx/access.log
sudo tail -n 20 /var/log/nginx/error.log
sudo journalctl -u lab-api.service -n 30 --no-pager
sudo rsyslogd -N1
# On ubuntu-mgmt:
sudo tail -n 20 /var/log/network/ubuntu-server.log
sudo logrotate -d /etc/logrotate.d/network
```

Ansible (run from the project `ansible/` directory):

```bash
ansible vlan20_servers -m ansible.builtin.ping
ansible ubuntu-server -b -m ansible.builtin.command -a 'whoami' -e ansible_become_password=
ansible-playbook playbooks/linux/configure-server-rsyslog.yml -e ansible_become_password= --check --diff
```

##### Status

**Completed / verified**
- [x] VLAN 20 IP addressing and default route verified
- [x] Connectivity to VLAN 30 management server verified
- [x] Internal DNS configured; internal and external resolution tested
- [x] Chrony configured to use management NTP server; synchronization confirmed (`^*`)
- [x] Ansible SSH and sudo access verified
- [x] Nginx static HTTP service and FastAPI endpoints used by VLAN 10 clients
- [x] Nginx configuration, syntax, listening ports, and access logs audited
- [x] FastAPI source, virtual environment, systemd unit, and journal logging audited
- [x] Selective central forwarding of Nginx access and Uvicorn logs verified
- [x] Nginx local access-log rotation observed
- [x] Central logrotate policy verified to include `ubuntu-server.log`
- [x] Run FastAPI under a dedicated non-root lab-api service account
- [x] Automate FastAPI application and systemd service deployment with Ansible
- [x] Implement structured JSON logging for FastAPI HTTP requests
- [x] Eliminate duplicate Uvicorn HTTP access logging
- [x] Verify JSON log forwarding to central syslog server
- [x] Verify central log archive creation
- [x] Verify actual central archive creation during log rotation
- [x] Implement structured application logging for future telemetry analysis
- [x] Implement common JSON event schema v1.0 across VLAN 10 clients and VLAN 20 FastAPI
- [x] Aligning the FastAPI logger with our common JSON schema v1.0.
- [x] Verify structured JSON forwarding to central syslog
- [x] Verify Nginx error-log forwarding with a controlled test
- [x] Audit and document iperf3 service configuration
- [x] Restrict iperf3 to VLAN 20 listening address using Ansible
- [x] Integrate iperf3 performance measurements into centralized JSON telemetry
- [x] Fix central rsyslog log rotation and file reopening
- [x] Configure Nginx reverse proxy for FastAPI using Ansible
- [x] Migrate VLAN 10 clients to access FastAPI through Nginx
- [x] Restrict Uvicorn to 127.0.0.1:8000
- [x] Verify direct FastAPI access is blocked
- [x] Integrate VLAN 20 FastAPI with VLAN 21 PostgreSQL.
- [x] Implement database-backed telemetry ingestion and retrieval.
- [x] Configure database-health diagnostics and structured logging.
- [x] Verify centralized logging and controlled database failure/recovery.
  
**Planned / pending**

- [ ] Integrate VLAN 20 application monitoring with the future
      VLAN 210 monitoring and telemetry platform.
      Dependency: VLAN 210 VM deployment and monitoring stack selection.

> Status reflects verified lab work through 31 December 2026. Planned items are not marked complete.
