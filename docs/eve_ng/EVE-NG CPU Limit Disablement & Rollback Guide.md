# EVE-NG CPU-limit service: disablement and rollback

**Date:** 2026-12-07  
**System:** EVE-NG Community 6.2.0-4, running as Proxmox VM 100  
**Change scope:** `cpulimit.service` systemd enablement and runtime state only

## Purpose and background

Investigate unnecessary SSD writes and repeated EVE-NG journal errors. The EVE-NG VM uses cgroup v2 (`stat -fc %T /sys/fs/cgroup` returned `cgroup2fs`), while its packaged CPU-limiting implementation expects cgroup v1:

- `/opt/unetlab/scripts/cpulimit_daemon.php` checks `/sys/fs/cgroup/pids/cpulimit/tasks`.
- `/opt/unetlab/html/includes/cli.php` attempts `cgclassify -g pids:/cpulimit` for QEMU nodes whose CPU-limit option is enabled.
- The missing v1 path produced repeated `grep: ... No such file or directory` journal messages.

The inspected lab files (`/opt/unetlab/labs/eve-101/lab-101.unl` and `sd-wan.unl`) explicitly set `cpulimit="0"` for every listed QEMU node. This does **not** guarantee that every possible lab or future node has CPU limiting disabled.

## Change performed

On the **EVE-NG guest**, as root:

```bash
systemctl disable --now cpulimit.service
```

This stopped the daemon and removed the auto-start symlink:

```text
Removed /etc/systemd/system/multi-user.target.wants/cpulimit.service.
```

The command also printed `Terminated`, consistent with the service's `ExecStop=/usr/bin/pkill -f cpulimit` action. Subsequent checks confirmed the service stopped.

**Files changed:** No PHP script or systemd unit content was edited. The persistent change is the removal of the systemd enablement symlink. There is no modified application file requiring a content backup. The original unit remains at `/etc/systemd/system/cpulimit.service`.

## Verification performed

On EVE-NG:

```bash
systemctl is-active cpulimit.service
# inactive
systemctl is-enabled cpulimit.service
# disabled
pgrep -af '[c]pulimit'
# no output
```

Journal activity was checked with:

```bash
journalctl --since '1 minute ago' --no-pager | wc -l
journalctl --since '1 minute ago' --no-pager | tail -20
```

Before the change: **132 lines in a minute**, dominated by repeated cgroup-path errors. After the change: `journalctl` displayed `-- No entries --` (the `wc -l` result of `1` counted that placeholder, not a journal event).

On the **Proxmox host**, the QEMU process for VM 100 was monitored using `/proc/$pid/io` across approximately 60 seconds:

pid=$(cat /var/run/qemu-server/100.pid)
cat /proc/$pid/io

| Measurement | Before change | After change |
|---|---:|---:|
| `write_bytes` delta over 60 s | 7,065,600 bytes | 4,390,912 bytes |
| Approx. write rate | 115 KiB/s | 71.5 KiB/s |
| Relative reduction | | ~37.9% |

These are separate short sampling windows; the difference is consistent with reduced background activity but cannot be attributed entirely to the service without controlled repeated measurements. The SSD was already healthy (SMART Percentage Used: 0%).

Also the io activity was also checked on **Proxmox host** for the NVMe EVE-NG resides on, approx. 47% reduction in background write throughput:

iostat -dx 5 nvme0n1:

| Metric | Before change | After change |
|---|---|---|
| Write operations  | ~18–20/s | ~7–9/s |
| Write throughput | ~100–115 KiB/s | ~55–57 KiB/s |
| Average write size | ~5–6 KiB | ~6–7 KiB |
| Disk utilization | ~0.8–1% | ~0.7–1% |


## Operational impact

- The CPU-limit daemon is not running and will not start automatically at boot.
- EVE-NG's per-node CPU-limiting feature will **not** function while the daemon is disabled, even if enabled on a new node.
- No appliance configuration, PHP script, VM disk setting, or Proxmox storage configuration was changed.
- The cgroup v1/v2 incompatibility is **not repaired**; disabling the service prevents its repeated errors.

## Rollback

**Warning:** Re-enabling the service restores its previous service state but also restores the repeated cgroup errors until compatibility is fixed. The `ExecStop` directive uses a broad `pkill -f cpulimit` match; review before future service stop operations if other CPU-limit processes have been added.

On **EVE-NG**, as root:

```bash
systemctl enable --now cpulimit.service
```

Verify:

```bash
systemctl is-enabled cpulimit.service
# expected: enabled
systemctl is-active cpulimit.service
# expected: active
pgrep -af '[c]pulimit'
journalctl -u cpulimit.service --since '5 minutes ago' --no-pager
```

To return to the **post-change disabled state** if necessary:

```bash
systemctl disable --now cpulimit.service
```

## Future consideration

If CPU limiting is needed for new EVE-NG appliances, first investigate a supported cgroup v2-compatible implementation that preserves the `cpulimit` per-node eligibility setting. Do not merely substitute Apache's cgroup for the dedicated eligibility group. Back up packaged scripts and the unit before any future code modification, and test against running and newly started nodes.
