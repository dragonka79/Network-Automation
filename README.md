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

- **VLAN 10 — Users**: Two Ubuntu Desktop VMs, generate different user traffic.
- **VLAN 20 — Application Server**: Ubuntu Server VM running Nginx and FastAPI; containerized application stack planned.
- **VLAN 21 — Database Server**: Ubuntu Server VM with PostgreSQL planned.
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
- Configure two Ubuntu clients in VLAN 10 with different simulated traffic profiles.
- Run Nginx and FastAPI services on the VLAN 20 application server.
- Provide DNS, NTP, DHCP, and central rsyslog services from the management VM.
- Forward structured syslog events from both VLAN 10 clients to the central syslog server.
- Automate Ubuntu client configuration and script deployment using Ansible.
- Save device configurations and operational data for analysis.
- Maintain automation scripts and lab documentation in GitHub.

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
│   └── backups/ 
    ├── inventory
    ├── playbooks          
├── configs/  
├── clients/ 
├── servers/ 
├── diagrams/ 
├── docs/
├── images/  
├── incidents/           # Incident documentation
├── pki/                 # PKI-related lab files
├── .env                 # Local credentials (not committed)
├── .gitignore
└── README.md
```

## Security and Operational Safety

- Store credentials in a local `.env` file.
- Never commit credentials, session cookies, private keys, or other secrets.
- Use trusted certificates and enable SSL verification outside the lab.
- Treat AI-generated diagnoses and configuration changes as proposals until validated.
- Use explicit safeguards, change validation, and post-change checks when testing automated remediation.

## Project Status

This is an active research and learning project. Basic authentication, inventory retrieval, configuration collection, Ansible playbook running to the devices are working. Broader telemetry integration, AI-assisted analysis, and controlled remediation are development goals.

The long-term objective is to explore a network operations workflow in which **telemetry provides context, topology provides relationships, AI assists with reasoning, and automation executes validated actions**.

## Lab Architecture

The diagram shows the current EVE-NG lab.

![Cisco Campus lab topology](images/aut-lab-topology.png)

