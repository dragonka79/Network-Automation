### AI-Assisted Network Lab - Ubuntu Application Server

#### Purpose

Application server for VLAN 20.
Provides internal services used by VLAN 10 clients to generate predictable application traffic for:
- network monitoring
- telemetry
- troubleshooting
- application health monitoring
- AI-assisted diagnostics

The server currently hosts Nginx and a small FastAPI application. It provides a baseline for future service-dependency and failure simulations.

#### Network

Hostname: ubuntu-server  
Operating system: Ubuntu Server 26.04.1 LTS  
VLAN: 20  
Lab IP: 10.0.20.50/24  
Lab interface: ens19  
Gateway: 10.0.20.1  
Secondary/home-network IP: 192.168.0.170/24 (ens18)  
Internal DNS: 10.0.30.50 (ens19)  
DNS search domain: lab.local  
NTP server: ubuntu-mgmt.lab.local (10.0.30.50)  

The IPv4 default route uses ens19. No DNS server is configured on ens18.

#### Application services

- Nginx: installed and serving HTTP requests from VLAN 10 clients.
- FastAPI: running a basic application with a health endpoint used by the clients.

VLAN 20 server:  
`10.0.20.50`  
Nginx endpoint:  
[http://10.0.20.50](http://10.0.20.50)  
FastAPI health endpoint:  
[http://10.0.20.50:8000/api/health](http://10.0.20.50:8000/api/health)

Application installation paths, service units, dependencies, and additional endpoints are pending a dedicated audit.

#### DNS and time synchronization

Netplan configuration:  
`/etc/netplan/00-installer-config.yaml`  
Ansible Netplan template:  
`ansible/templates/linux/netplan-ubuntu-server-config.yaml.j2`  
Ansible DNS playbook:  
`ansible/playbooks/linux/configure_dns.yml`  

Chrony service:  
`chrony.service`  
Lab NTP source file:  
`/etc/chrony/sources.d/lab-ntp.sources`  
NTP source entry:  
`server 10.0.30.50 iburst`  
Ansible Chrony template:  
`ansible/templates/linux/chrony-client.conf.j2`  
Ansible NTP playbook:  
`ansible/playbooks/linux/configure_ntp.yml`  

The original Ubuntu public NTP source file was preserved as `ubuntu-ntp-pools.sources.disabled`. Chrony now selects the management server (`^*`).

#### Ansible management

Inventory group: `vlan20_servers`  
Inventory host: `ubuntu-server`  

- Ansible SSH connectivity verified.
- Privilege escalation through passwordless sudo verified for the lab account `zolcs`.
- Netplan DNS settings deployed and activated through Ansible.
- Chrony configuration deployed and service restarted through Ansible.
- The current inventory inherits a become password; the tested commands override it with `-e ansible_become_password=` where passwordless sudo is configured.

#### Useful commands

Check network addresses and routing:

```bash
ip -br addr
ip route
```

Check DNS configuration and resolution:

```bash
resolvectl status
resolvectl query ubuntu-mgmt.lab.local
resolvectl query google.com
```

Check time synchronization:

```bash
timedatectl status
systemctl status chrony
chronyc sources -v
chronyc tracking
```

Check application endpoints:

```bash
curl -I http://10.0.20.50
curl http://10.0.20.50:8000/api/health
```

Inspect Nginx (service configuration to be audited):

```bash
systemctl status nginx
sudo nginx -t
```

Check Ansible connectivity from the automation VM (run in the Ansible project directory):

```bash
ansible vlan20_servers -m ansible.builtin.ping
ansible ubuntu-server -b -m ansible.builtin.command -a 'whoami' -e ansible_become_password=
```

Preview NTP configuration changes:

```bash
ansible-playbook playbooks/linux/configure_ntp.yml \
  -e ansible_become_password= --check --diff
```

#### Status

- [x] VLAN 20 IP addressing and default route verified
- [x] Connectivity to VLAN 30 management server verified
- [x] Internal DNS configured and internal/external resolution tested
- [x] Chrony configured to use management NTP server
- [x] NTP synchronization confirmed (`^*`)
- [x] Ansible SSH and sudo access verified
- [x] Nginx and FastAPI basic endpoints used by VLAN 10 clients
- [x] Detailed Nginx configuration audit
- [x] Detailed FastAPI configuration and service audit
- [x] Centralized application-server log forwarding + logrotation
- [x] Nginx access logging and log rotation verified
- [x] FastAPI/Uvicorn systemd service and application logging verified
- [ ] Docker Engine / Docker Compose deployment (not confirmed installed)
- [ ] Application integration with planned VLAN 21 PostgreSQL server
- [ ] Monitoring and telemetry integration
- [ ] Run FastAPI under a dedicated non-root service account
- [ ] Automate FastAPI deployment and systemd service management with Ansible
- [ ] Implement structured application logging for future telemetry analysis
- [ ] Evaluate Nginx as a reverse proxy for FastAPI
- [ ] Audit and document iperf3 service configuration
