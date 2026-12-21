# Dedicated Docker VM in VLAN 40: Future Work

**Status:** Planned only. No VLAN 40 VM, network configuration, Docker Engine, or Compose installation has been confirmed.

## Purpose and decision

Create a **separate Ubuntu VM on Proxmox**, connected to a proposed **VLAN 40**, for Docker Engine and Docker Compose experiments. Keep the existing VLAN 20 `ubuntu-server` services (Nginx, FastAPI, iperf3, and centralized logging) running natively and unchanged.

**Why:**
- Isolate experimental containers and controlled failures from the stable VLAN 20 traffic baseline.
- Learn repeatable Git-to-Ansible deployment of containerized applications.
- Test least-privilege network segmentation, application dependencies, and recovery.
- Collect container lifecycle, resource, and application telemetry for future AIOps correlation.

## Proposed starting design (not yet implemented)

| Item | Proposal |
|---|---|
| VM hostname | `ubuntu-docker` |
| VLAN | 40 |
| VM lab address | `10.0.40.50` (reserve/confirm before use) |
| Platform | Proxmox Ubuntu Server VM |
| Initial sizing | 2 vCPU, 4 GiB RAM, 40 GiB disk; adjust to available capacity and workload |
| Container platform | Docker Engine + Docker Compose plugin |
| Administration | Ansible from `ubuntu-automation` (VLAN 200) |
| DNS, NTP, central syslog | Existing `ubuntu-mgmt` services (VLAN 30) |
| Initial workloads | Small disposable test containers; no migration of existing services |

## TODO checklist

### 1. Design and provision
- [ ] Confirm VLAN 40 ID, subnet, gateway, routing, and EVE-NG/Proxmox connectivity.
- [ ] Check available Proxmox CPU, memory, and storage before sizing the VM.
- [ ] Create Ubuntu Server VM; attach to intended VLAN 40 network.
- [ ] Assign/reserve lab IP and register `ubuntu-docker.lab.local` in internal DNS.
- [ ] Verify DNS, default route, NTP synchronization, and reachability to management services.
- [ ] Add host to Ansible inventory in an appropriate dedicated group; verify SSH and sudo.

### 2. Security and network baseline
- [ ] Define minimum necessary flows: VLAN 200 management; VLAN 30 DNS/NTP/syslog; selected test ports from VLAN 10; optional, explicitly permitted connections to VLANs 20/21.
- [ ] Implement and verify firewall/ACL rules, including negative tests for denied flows.
- [ ] Review Docker-published-port behavior and host firewall interactions before publishing any ports.
- [ ] Avoid unnecessary Docker socket access and membership in the privileged `docker` group; evaluate rootless mode if appropriate.
- [ ] Establish OS update, SSH, storage, and backup/snapshot practices.

### 3. Install Docker through Ansible
- [ ] Verify OS release, architecture, disk capacity, and absence of conflicting container packages.
- [ ] Add Docker's official Ubuntu APT repository and signing key using Ansible.
- [ ] Install Docker Engine, CLI, containerd, Buildx, and the Compose plugin.
- [ ] Verify `docker version`, `docker compose version`, daemon status, and reboot persistence.
- [ ] Review daemon defaults, logging driver/rotation, network settings, and resource limits.
- [ ] Run an isolated smoke-test container **without publishing ports**.

### 4. Deploy a first Compose experiment
- [ ] Store Compose YAML, application code, and Ansible deployment tasks in the Network-Automation Git repository.
- [ ] Start with a lightweight disposable stack (for example, a test API and Redis), not the existing VLAN 20 FastAPI.
- [ ] Define container networks, health checks, restart behavior, and explicit resource limits.
- [ ] Use volumes only where persistence is required; verify backup and cleanup behavior.
- [ ] Confirm repeatable deployment, idempotency, and safe teardown through Ansible.

### 5. AIOps observability and failure tests
- [ ] Forward selected host and container events to central logging without exposing credentials or sensitive payloads.
- [ ] Align application events with the lab JSON schema v1.0 (UTC timestamps, hostname, service, event, status, and relevant measurements).
- [ ] Collect CPU, memory, container state, restart counts, and service health measurements.
- [ ] Establish a healthy baseline, then test one controlled fault at a time: container stop/crash, dependency outage, blocked port, or resource limit.
- [ ] Correlate client observations, container events, host logs, and firewall/ACL evidence.
- [ ] Restore the baseline with Ansible and verify recovery.

## Constraints and cautions

- VLAN 40, `ubuntu-docker`, and `10.0.40.50` are **proposals**, not confirmed resources.
- Do not move Nginx, FastAPI, or iperf3 from VLAN 20 merely to adopt Docker.
- PostgreSQL remains planned for VLAN 21; containerizing it is a separate decision.
- A separate VM reduces blast radius, but does not replace network policy or container security.
- Docker images, volumes, and logs need explicit disk-capacity and retention planning.

