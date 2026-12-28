# Ansible Playbook Idempotency: Why and When to Check It

## What idempotency means

An idempotent Ansible playbook converges a managed host to its declared desired state. Once that state is reached, running the playbook again should not make additional configuration changes.

Typical result for a configuration deployment:

| Execution | Expected result |
|---|---|
| First run after a real change | `changed > 0` is normal |
| Second run with no new inputs | `changed=0`, `failed=0` |
| Later runs with unchanged inputs | `changed=0`, `failed=0` |

A `changed=0` recap is useful evidence, **not a guarantee** that the playbook is correct: it may skip tasks, miss drift, or report changes inaccurately. Functional verification is a separate requirement.

## Why check idempotency?

- **Avoid unnecessary disruption:** prevent needless restarts of `systemd` services, application redeployments, and network-device configuration updates.
- **Detect unstable automation:** catch tasks that always report `changed` (for example, unconditional `shell` commands or poorly scoped templates).
- **Make drift visible:** a future change report should correspond to a real difference in managed state.
- **Support repeatable recovery:** rerunning a playbook after an interruption should converge safely rather than compound changes.
- **Improve operational signals:** fewer artificial changes mean less noise in logs, change reviews, and AIOps telemetry.

## When to check

| Situation | Recommendation | What to watch |
|---|---|---|
| New configuration playbook | **Always**, after initial deployment | Second run should converge without changes |
| Existing playbook modified | **Always**, after deployment | No unrelated file, permission, or service changes |
| Cisco IOS / FortiGate configuration | **Always**, ideally in a lab first | Repeated config commands, unintended saves or reloads; device modules may have limited check-mode support |
| Linux files, packages, users, permissions | **Always** for state-setting tasks | Template stability, ownership, package version drift |
| `systemd` unit or application deployment | **Always** | Restart handlers should not fire without real changes |
| Firewall / ACL rules | **Always** | Duplicate rules, rule ordering, unexpected access changes |
| PostgreSQL roles, privileges, schema | **Always** for declarative changes | Repeated DDL/GRANT operations and permissions drift |
| Read-only verification playbook | Usually not necessary | It should not mutate state in the first place |
| Backup, rotation, periodic maintenance | **Evaluate by intent** | Creating a new backup or rotating logs may intentionally change state each run |
| One-time migrations or destructive operations | Test separately in a safe environment | Do not assume a second execution is safe |

## Recommended workflow for the AIOps lab

### 1. Review proposed changes

```bash
ansible-playbook playbooks/linux/deploy-client-01-json-traffic-generator.yml \
  -e ansible_become_password= --check --diff
```

Check that the diff contains **only** intended changes. Note that `--diff` can reveal secrets in some tasks; use `no_log: true` where appropriate and avoid sharing sensitive output.

### 2. Apply the configuration

```bash
ansible-playbook playbooks/linux/deploy-client-01-json-traffic-generator.yml \
  -e ansible_become_password=
```

Review the recap and handler activity. A change and restart can be expected on the first deployment.

### 3. Verify actual functionality

For the VLAN 10 telemetry clients, verify that:

- The traffic-generator service is active.
- Fresh events reach PostgreSQL through the authenticated HTTPS API.
- Existing JSON syslog events still reach `/var/log/network/client-01.log` or `client-02.log` on `ubuntu-mgmt`.

A playbook can be idempotent yet deploy a broken application, so do not skip this step.

### 4. Check convergence

```bash
ansible-playbook playbooks/linux/deploy-client-01-json-traffic-generator.yml \
  -e ansible_become_password= --check --diff
```

For a stable, check-mode-compatible deployment, expect `changed=0` and `failed=0`. Check mode predicts changes; it does **not** execute every task or prove runtime idempotency.

### 5. Stronger verification when appropriate

In a controlled environment, rerun the playbook **without** `--check` and verify `changed=0` and that no service restart occurred. This matters particularly for custom `command`/`shell` tasks, handlers, network modules, and tasks with incomplete check-mode support.

Then review the Git diff and commit the verified configuration and documentation.

## Common causes of failed idempotency

| Symptom | Likely cause | Better approach |
|---|---|---|
| `command` or `shell` always reports changed | Ansible cannot infer desired state | Prefer a dedicated module, or use `creates`, `removes`, `changed_when`, and explicit state checks |
| Service restarts on every run | A template or task changes every time | Stabilize generated content and notify handlers only on real changes |
| File differs on every run | Nondeterministic timestamps, ordering, or whitespace | Generate deterministic templates and sorted data |
| Firewall rules accumulate | Imperative append operations | Use declarative rule modules or compare existing rules before adding |
| Check mode passes but live run changes | Module/task lacks full check-mode support | Validate with a safe normal rerun |

## Verified example from this lab

After deploying telemetry-enabled traffic generators to `client-01` and `client-02`, both deployment playbooks were run again with `--check --diff`:

```text
client-01 : ok=3 changed=0 unreachable=0 failed=0
client-02 : ok=3 changed=0 unreachable=0 failed=0
```

This confirms **check-mode convergence for the tested deployment tasks**. Separately, PostgreSQL queries and central rsyslog logs confirmed that telemetry ingestion and forwarding worked. It does not prove every task would behave identically on a second live execution.

## Practical rule

**Dry run and diff → Deploy → Functional verification → Idempotency check → Git commit.**

Check idempotency whenever the playbook is intended to maintain a stable desired state. For intentionally recurring actions, define the expected change behavior instead of forcing `changed=0`.
