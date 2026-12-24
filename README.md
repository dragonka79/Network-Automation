# AI-Assisted Network Automation Lab

An experimental network automation and observability lab built with Proxmox VE, EVE-NG, Cisco virtual routers and switches, Cisco ASAv, FortiGate,
Ubuntu, Python, and Ansible. 
The goal is to explore how **network telemetry, topology awareness, AI-assisted troubleshooting, and controlled automation** can work together.
The lab uses a realistic campus network and separate application, management, automation, and monitoring segments. 

## Objectives

- **Network automation:** Automate repetitive tasks through APIs, Python, and Ansible.
- **Telemetry and observability:** Collect and analyze network state, device health, events, and operational data.
- **Topology awareness:** Build an understanding of network devices, links, routing, and dependencies.
- **AI-assisted troubleshooting:** Use **local language models** to interpret telemetry, correlate symptoms, and help identify root causes.
- **Controlled remediation:** Explore AI-assisted corrective actions with validation and safeguards.
- **Reproducible experiments:** Use virtual network environments to simulate failures, test hypotheses, and evaluate automation workflows.

## Lab Environment

| Component | Details |
|---|---|
| Hardware | CPU E5-2680, 128 GB RAM |
| Virtualization | Proxmox VE |
| Network emulation | EVE-NG |
| Cisco Firewall | ASAv 9.22(1)1 |
| Fortigate Firewall | FGT-VM64-KVM v8.0.2 |
| Core routers | Cisco IOSv 15.9(3)M6 |
| Distribution, access and management switches | Cisco Virtual IOS L2 Experimental Version 15.2 |
| Automation server VM | Ubuntu 22.04.5 LTS |
| Management, Linux server and clients VM | Ubuntu 26.04 LTS |
| Automation tools | Python 3.10, Ansible 2.17 |
| AI platform | Local LLMs with Ollama planned for integration |

## Current / Planned VLAN and VM Structure

- **VLAN 10 — Users**: Two Ubuntu Desktop VMs (`client-01`, `client-02`) generating simulated application and user traffic, with structured JSON event logging and central syslog forwarding.
- **VLAN 20 — Application Server**: `ubuntu-server` (`10.0.20.50`) runs Nginx as a reverse proxy to FastAPI/Uvicorn bound to loopback under a dedicated non-root service account. Application deployment and logging are Ansible-managed. A dedicated Docker/Compose VM is a separate future project in VLAN 40.
- **VLAN 21 — Database Server**: `ubuntu-db` (`10.0.21.50`) runs PostgreSQL 18 with application database `labdb` and least-privilege role `lab_api`. Access from VLAN 20 is authenticated and restricted by UFW and Cisco distribution-switch ACLs.
- **VLAN 30 — OOB Management**: Ubuntu Server VM, act as the recovery and management network, providing DNS, NTP, DHCP, and central rsyslog services.
- **VLAN 40 - Dedicated Docker VM**: Ubuntu Server VM for Docker Engine and Docker Compose experiments
- **VLAN 200 — Automation**: Ubuntu Server VM running Python and Ansible; source of truth; Github integration
- **VLAN 201 — AI** VM for local LLMs; Ollama; dual-NIC configuration for potential remote GPU access.
- **VLAN 210 — Telemetry**: Planned VM for metrics, logs, traces and probes.
- **Future**: Possible dedicated AI VM gateway.

## Current Implementation

- Authenticate and connect to network devices from the automation VM.
- Retrieve and decode device configurations and inventory information.
- Use Python (VS Code) and Ansible to retrieve and deploy configurations.
- Configure two VLAN 10 clients with distinct simulated traffic profiles, including application requests and network/file-transfer tests; emit structured JSON events and forward selected logs to central rsyslog.
- Run Nginx as a reverse proxy to a loopback-only FastAPI/Uvicorn service on VLAN 20; deploy application code and service configuration through Ansible, with a dedicated non-root account and centralized structured request logging.
- Provide DNS, NTP, DHCP, and central rsyslog services from the management VM.
- Forward structured events from both VLAN 10 clients and the VLAN 20 application to the central syslog server.
- Automate Ubuntu client configuration, traffic-generator scripts, and application deployment using Ansible.
- Save device configurations and operational data for analysis.
- Deploy PostgreSQL 18 on VLAN 21; create `labdb` and `lab_api` with Ansible, store the application credential in Ansible Vault, and verify remote authentication from `ubuntu-server`.
- Restrict PostgreSQL TCP/5432 to `10.0.20.50` using `ubuntu-db` UFW rules and outbound `VLAN21-POSTGRESQL` ACLs on `dist-1` and `dist-2`; verify authorized access, denied client access, and ACL counters.
- Manage Cisco IOS ACLs with the idempotent `cisco.ios.ios_acls` resource module and save verified switch running configurations to startup-config with a reusable Ansible playbook.
- Maintain automation scripts and lab documentation in GitHub.

## VLAN 10/20/21 Implementation Status

| Segment | Completed | Next work |
|---|---|---|
| VLAN 10 | Two client traffic generators; structured JSON event schema; centralized forwarding | Expand controlled failure scenarios and end-to-end database-backed API tests |
| VLAN 20 | Nginx reverse proxy; non-root FastAPI service; Ansible deployment; request logging; PostgreSQL client connectivity and authentication verified | Add database-backed endpoints, connection configuration and secrets, schema-specific privileges, and failure handling |
| VLAN 21 | PostgreSQL 18; `labdb`/`lab_api`; Vault-protected credentials; SCRAM authentication; `PUBLIC` database access revoked; UFW and dual-switch ACL protection tested | Backups and restore testing; PostgreSQL logging/monitoring; TLS review; infrastructure persistence checks |

**VLAN 21 follow-up checks:** verify EVE-NG `eth5`/`pnet5` persistence after reboot, core OSPF learning, management Netplan configuration in Git/Ansible, and PostgreSQL playbook idempotency (including removal of any temporary forced restart task).

## Planned Development

### 1. Network Automation

Extend the Python API client and Ansible workflows to automate service VPNs, monitoring configuration, device onboarding, and configuration deployment.

### 2. Telemetry and Topology Awareness

Collect operational data and develop a network model that represents devices, links, routing relationships, and service dependencies.

### 3. AI-Assisted Network Operations

Integrate locally hosted LLMs through Ollama and an appropriate orchestration layer. Provide relevant topology and telemetry context so the AI can assist with state analysis, fault isolation, and root-cause investigation.

### 4. Validation and Remediation

Build repeatable failure scenarios in EVE-NG. Evaluate proposed corrective actions, validate their expected effects, and explore controlled execution with safeguards and post-change verification.

### 5. Documentation and Reproducibility

Document experiments, automation workflows, failure scenarios, and results. Share reusable code and findings through GitHub.

## Main Project Structure

```text
Network-Automation/
├── ansible/                 # Ansible automation
    ├── applications
    ├── backups
    ├── inventory
    ├── playbooks   
    ├── roles
    ├── templates   
    └── vars     
├── configs/  
├── clients/ 
├── servers/ 
├── diagrams/ 
├── docs/
├── images/  
├── incidents/           # Incident documentation
├── pki/                 # PKI-related lab files
├── Proxmox
├── .env                 # Local credentials (not committed)
├── .gitignore
└── README.md
```

## Security and Operational Safety

- Keep local-only credentials in an uncommitted `.env` file where appropriate; use encrypted Ansible Vault variables for deployed secrets (including the PostgreSQL application password).
- Never commit credentials, session cookies, private keys, or other secrets.
- Use trusted certificates and enable SSL verification outside the lab.
- Treat AI-generated diagnoses and configuration changes as proposals until validated.
- Use explicit safeguards, change validation, and post-change checks when testing automated remediation.

## Project Status

This is an active research and learning project. Device inventory and configuration automation, VLAN 10 traffic generation, VLAN 20 application services, and the VLAN 21 PostgreSQL security baseline are implemented and tested. Database-backed API features, backups, broader telemetry integration, AI-assisted analysis, and controlled remediation remain development goals.

The long-term objective is to explore a network operations workflow in which **telemetry provides context, topology provides relationships, AI assists with reasoning, and automation executes validated actions**.

## Lab Architecture

The diagram shows the current EVE-NG lab.

![Cisco Campus lab topology](images/aut-lab-topology.png)

