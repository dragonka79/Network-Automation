####### AI-Assisted Network Lab - VLAN 210 Monitoring and Telemetry Server

####### Purpose
Dedicated Ubuntu VM in VLAN 210 for lab-wide observability: metrics, logs, traces, probes, and visualization. All lab devices and application dependencies are in scope. AI inference and diagnosis belong to the separate planned VLAN 201 AI VM (Ollama), not this VM. Existing VLAN 30 rsyslog and VLAN 21 PostgreSQL telemetry remain in place.

####### Network
- Hostname: ubuntu-tm (ubuntu-tm.lab.local)
- OS: Ubuntu Server 26.04.1 LTS
- Initial VM allocation: 2 vCPU, 4 GB RAM, 40 GB disk; can be expanded later if needed
- VLAN 210 interface: ens19, 10.0.210.50/24; MAC bc:24:11:26:92:6f
- Campus default gateway: 10.0.210.1 via ens19
- Secondary/home interface: ens18, 192.168.0.176/24; MAC bc:24:11:06:fe:ab; no default route
- Internal DNS: 10.0.30.50 via ens19; search domain lab.local
- Netplan: /etc/netplan/00-installer-config.yaml

####### Switching and routing
- ubuntu-tm ens19 -> access-3 Gi0/3: access VLAN 210 (TELEMETRY), port connected
- SVIs: dist-1 10.0.210.2/24, dist-2 10.0.210.3/24; HSRP VIP 10.0.210.1
- HSRP: dist-2 active (priority 110), dist-1 standby (priority 100); OSPF process 1, area 0 configured on both VLAN 210 SVIs
- Distribution Port-channel1 permits VLAN 210
- Playbook ansible/playbooks/ios/configure_vlan210.yml deployed VLAN and access/trunk changes; ansible/playbooks/ios/verify_vlan210.yml verified switch output, with no failures
- Existing VLAN 21 playbook trunk lines updated to allow 21,210, preventing future VLAN 21 deployments from removing VLAN 210
- OSPF end-to-end route propagation and detailed ACL behavior have not been separately verified for VLAN 210

####### DNS and time synchronization
- DNS record 10.0.210.50 ubuntu-tm.lab.local ubuntu-tm added through ansible/vars/dns_hosts.yml and ansible/playbooks/linux/add_dns_hosts.yml
- dnsmasq on ubuntu-mgmt reads /etc/dnsmasq/lab.hosts through /etc/dnsmasq.d/lab.conf; configuration validation and restart succeeded
- Chrony managed by ansible/playbooks/linux/configure_ntp.yml, extended to group vlan210_servers, deployed with --limit ubuntu-tm
- Internal NTP source: /etc/chrony/sources.d/lab-ntp.sources, server 10.0.30.50 iburst; Ubuntu public pool source disabled by playbook
- chronyc sources -n selected ubuntu-mgmt.lab.local (^*); chronyc tracking reported stratum 4, normal leap status and synchronized clock

####### Centralized logging
- Local rsyslog active; imuxsock and imklog loaded; authentication events present in /var/log/auth.log
- Selective forwarding template: ansible/templates/linux/50-telemetry-forwarding.conf.j2
- Deployment: ansible/playbooks/linux/configure-telemetry-rsyslog.yml -> /etc/rsyslog.d/50-telemetry-forwarding.conf
- Forwarding filters: auth/authpriv facilities, syslog severity 0-3, and chronyd program messages; local logging preserved
- Destination: ubuntu-mgmt (10.0.30.50), UDP/514; central file /var/log/network/ubuntu-tm.log
- Central logrotate /etc/logrotate.d/network matches /var/log/network/*.log, daily policy with seven rotations and archived logs; debug output recognized ubuntu-tm.log; actual first rotation not yet verified

####### Ansible management
- Inventory host: ubuntu-tm, group vlan210_servers, ansible_host: ubuntu-tm.lab.local in ansible/inventory/hosts.yml
- Relevant playbooks:
  - ansible/playbooks/ios/configure_vlan210.yml
  - ansible/playbooks/ios/verify_vlan210.yml
  - ansible/playbooks/linux/add_dns_hosts.yml
  - ansible/playbooks/linux/configure_ntp.yml
  - ansible/playbooks/linux/configure-telemetry-rsyslog.yml
  - ansible/playbooks/linux/configure-telemetry-storage.yml
  - ansible/playbooks/linux/configure-prometheus.yml
  - ansible/playbooks/linux/configure-prometheus-self-monitoring.yml
  - ansible/playbooks/linux/test-prometheus-self-monitoring.yml
  - ansible/playbooks/linux/install-grafana.yml
- Changes were reviewed with Ansible check mode and validated with live command outputs; a post-deployment idempotency rerun for VLAN 210 and rsyslog was not documented
- For future long package installations on this bandwidth-limited lab, use Ansible async/poll (for example async: 7200, poll: 15); this provides periodic status checks, not live download percentages

####### Monitoring and telemetry platform
- Storage deployed via Ansible: ubuntu-vg/monitoring-lv, 19 GB ext4, mounted persistently at /var/lib/monitoring; root ubuntu-lv remains approximately 19 GB, unchanged. The volume group has no remaining free extents.
- Prometheus 2.53.5+ds1 installed from Ubuntu packages, running and enabled via prometheus.service; packaged systemd unit preserved
- Prometheus TSDB: /var/lib/monitoring/prometheus, owned by prometheus; retention 7d through /etc/default/prometheus
- Global scrape and rule evaluation intervals 30s; Prometheus self-scrape 30s; scrape timeout 10s
- Node Exporter installed alongside Prometheus and active. Both local targets (localhost:9090 and localhost:9100) reported UP with no scrape errors and 30s intervals
- Prometheus self-monitoring rules: /etc/prometheus/rules/self-monitoring.yml; template ansible/templates/linux/prometheus-self-monitoring.yml.j2
- Alerts: UbuntuTMFilesystemWarning (>=75% for 5m), UbuntuTMFilesystemCritical (>=90% for 2m), UbuntuTMNodeExporterDown (up == 0 for 2m). Rules loaded, health=ok, and inactive under normal conditions
- Synthetic rule tests deployed from ansible/tests/prometheus-self-monitoring.test.yml and run on ubuntu-tm via promtool test rules: SUCCESS. No actual disk pressure or exporter interruption induced
- Grafana OSS 13.4.1 installed via official Grafana APT repository and Ansible; grafana-server active; /api/health reports database=ok; listening on *:3000
- Agreed stack: Prometheus + Grafana first, then SNMP Exporter for Cisco/FortiGate/ASAv; Icinga or Alertmanager only if more sophisticated alerting is needed
- Loki, Blackbox Exporter, network-device exporters and traces not yet deployed. VLAN 201 remains responsible for future AI analysis; possible Grafana MCP integration later
- Preserve VLAN 30 central rsyslog and VLAN 21 PostgreSQL application telemetry rather than migrating them prematurely

####### Useful commands

**Network and DNS (ubuntu-tm)**
```bash
ip -br address
ip route
ping -c 3 10.0.210.1
ping -c 3 10.0.30.50
resolvectl status
resolvectl query ubuntu-mgmt.lab.local
```

**Time synchronization (ubuntu-tm)**
```bash
timedatectl status
chronyc sources -n
chronyc tracking
```

**Ansible (from Network-Automation/ansible/)**
```bash
ansible-inventory --graph
ansible ubuntu-tm -m ansible.builtin.ping
ansible-playbook playbooks/ios/verify_vlan210.yml
ansible-playbook playbooks/linux/configure_ntp.yml --limit ubuntu-tm --check --diff
ansible-playbook playbooks/linux/configure-telemetry-rsyslog.yml --check --diff
ansible-playbook playbooks/linux/configure-prometheus.yml --check --diff
ansible-playbook playbooks/linux/configure-prometheus-self-monitoring.yml --check --diff
ansible-playbook playbooks/linux/test-prometheus-self-monitoring.yml
```

**Logging checks**
```bash
# On ubuntu-tm:
systemctl is-active rsyslog
sudo rsyslogd -N1
logger -p authpriv.notice -t lab-telemetry-test "vlan210_rsyslog_test status=ok"
# On ubuntu-mgmt:
sudo grep -F 'vlan210_rsyslog_test status=ok' /var/log/network/ubuntu-tm.log
sudo logrotate -d /etc/logrotate.d/network 2>&1 | grep -A5 'ubuntu-tm.log'
```

**Storage, Prometheus and Grafana (ubuntu-tm)**
```bash
sudo lvs
sudo vgs
findmnt /var/lib/monitoring
df -h / /var/lib/monitoring
systemctl is-active prometheus prometheus-node-exporter grafana-server
curl -s http://localhost:9090/api/v1/targets | python3 -m json.tool
curl -s http://localhost:9090/api/v1/rules | python3 -m json.tool
curl -sG http://localhost:9090/api/v1/query --data-urlencode 'query=lab:filesystem_usage_percent' | python3 -m json.tool
curl -s http://localhost:3000/api/health
sudo ss -ltnp | grep ':3000'
```

####### Status

**Completed / verified**
- [x] Ubuntu VM installed and upgraded; minimal resource allocation chosen
- [x] VLAN 210 access port and trunk extension deployed; VLAN 21 preserved
- [x] Distribution VLAN 210 SVIs and HSRP states inspected
- [x] VLAN 210 gateway and VLAN 30 connectivity verified
- [x] Dual-NIC Netplan configured with campus default route
- [x] Central DNS record deployed and resolution verified
- [x] Ansible inventory, SSH connectivity, and passwordless sudo established
- [x] Chrony synchronized to internal ubuntu-mgmt NTP source
- [x] Selective rsyslog forwarding deployed and validated
- [x] Authentication-facility test message received centrally
- [x] Central logrotate policy confirmed to include ubuntu-tm.log
- [x] Dedicated 19 GB monitoring LV created, formatted, mounted and registered in fstab; root LV preserved
- [x] Prometheus deployed with dedicated TSDB path and seven-day retention
- [x] Prometheus and Node Exporter UP at 30-second scrape intervals
- [x] Root and monitoring filesystem metrics and recording rule verified
- [x] Warning, critical and exporter-down alert rules loaded and evaluated successfully
- [x] Synthetic promtool alert tests passed
- [x] Grafana OSS 13.4.1 installed, running and responding to local health API

**Planned / pending**
- [ ] Verify Grafana browser access from home PC at http://192.168.0.176:3000 and change initial administrator password (next session)
- [ ] Restrict Grafana TCP/3000 access to trusted networks and configure appropriate authentication/HTTPS
- [ ] Provision Prometheus as Grafana data source (http://localhost:9090); create initial self-monitoring dashboards
- [ ] Deploy SNMP Exporter and progressively monitor Cisco, FortiGate and ASAv devices
- [ ] Decide notification workflow using Grafana Alerting; defer Icinga/Alertmanager unless needed
- [ ] Verify actual scheduled central rotation/archive for ubuntu-tm.log
- [ ] Optionally verify forwarding of other selected categories (severity 0-3 and Chrony) with controlled tests
- [ ] Review sudo least privilege and Ansible configuration idempotency
- [ ] Add availability probes and expand monitoring across all lab devices
- [ ] Evaluate Loki integration with existing central rsyslog without duplicate ingestion
- [ ] Introduce traces only when justified by application instrumentation and resources
- [ ] Integrate VLAN 210 evidence with the future VLAN 201 AI platform for topology-aware diagnosis and remediation recommendations

Status reflects observed work in this VLAN 210 conversation through 2 January 2027. Planned items are not marked complete.
