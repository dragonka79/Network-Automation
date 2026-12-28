# NTP Configuration and Verification: Quick Reference

Reusable commands for Ubuntu/Linux systems running **Chrony**, including Ansible automation.

## 1. Check NTP status

```bash
timedatectl status
```
Shows whether the system clock is synchronized and NTP is active.

```bash
systemctl status chrony
```
Checks whether the Chrony service is running.

```bash
chronyc tracking
```
Displays synchronization details, including stratum, reference source, and clock offset.

```bash
chronyc sources -v
```
Lists NTP sources and their status.

Important indicators:
- `^*`: Selected synchronization source.
- `^+`: Additional usable source.
- `^?`: Source currently unusable or not yet selectable.
- `Reach`: Octal register showing recent NTP reachability.

## 2. Examine Chrony configuration

```bash
cat /etc/chrony/chrony.conf
```

Check configured NTP sources:

```bash
grep -RHnE '^[[:space:]]*(server|pool|peer)' \
  /etc/chrony/sources.d/ \
  /etc/chrony/conf.d/
```

Check additional configuration directories:

```bash
grep -E '^[[:space:]]*(sourcedir|confdir|include)' \
  /etc/chrony/chrony.conf
```

## 3. Test an NTP server

```bash
chronyd -Q 'server <NTP_SERVER_IP> iburst'
```

Example:

```bash
chronyd -Q 'server 10.0.30.50 iburst'
```

Performs a one-time time-offset measurement without adjusting the system clock.

## 4. Validate and activate Chrony configuration

Validate:

```bash
sudo chronyd -p -f /etc/chrony/chrony.conf
```

Restart after configuration changes:

```bash
sudo systemctl restart chrony
```

Verify:

```bash
chronyc sources -v
chronyc tracking
```

## 5. Ansible: Check multiple hosts

Execute from the Ansible project directory with its configured inventory.

**Check Chrony service:**

```bash
ansible '<INVENTORY_GROUP>' \
  -m ansible.builtin.command \
  -a "systemctl is-active chrony"
```

**Check NTP sources:**

```bash
ansible '<INVENTORY_GROUP>' \
  -m ansible.builtin.command \
  -a "chronyc sources -v"
```

**Check synchronization details:**

```bash
ansible '<INVENTORY_GROUP>' \
  -m ansible.builtin.command \
  -a "chronyc tracking"
```

Multiple inventory groups can be selected with `group1:group2`.

## 6. Ansible: Configure NTP

**Preview changes:**

```bash
ansible-playbook playbooks/linux/configure_ntp.yml \
  --check --diff
```

**Apply configuration:**

```bash
ansible-playbook playbooks/linux/configure_ntp.yml
```

For the current lab, append `-e ansible_become_password=` to override the inherited sudo password where passwordless sudo is configured. Do not assume this is appropriate for other hosts.

The lab playbook:
1. Backs up existing NTP sources.
2. Deploys the internal NTP source.
3. Validates Chrony configuration.
4. Restarts Chrony when necessary.
5. Checks configured sources.

## Final verification checklist

- [ ] Chrony service active.
- [ ] Correct NTP server configured.
- [ ] NTP server reachable.
- [ ] `chronyc sources -v` shows `^*`.
- [ ] `chronyc tracking` reports `Leap status: Normal`.
- [ ] System clock synchronized.

> These commands apply to Linux systems running Chrony. Cisco IOS, ASA, and FortiGate use different commands and configuration methods.
