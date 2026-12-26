# VLAN 21 PostgreSQL Telemetry Schema and Events

## Purpose and current status

The AIOps lab now stores structured telemetry events in PostgreSQL on **`ubuntu-db` (VLAN 21)**, accessed through the existing FastAPI application on **`ubuntu-server` (VLAN 20)**. The first event was successfully inserted and retrieved from **Client-01 (VLAN 10)** through Nginx.

**Status:** Schema, table, privileges, POST and GET API endpoints deployed and tested. Automated client submission and API client authentication are **not yet implemented**.

## Data path

1. VLAN 10 client sends HTTP request to `ubuntu-server.lab.local`.
2. Nginx reverse-proxies `/api/` to FastAPI/Uvicorn on `127.0.0.1:8000`.
3. FastAPI uses psycopg 3 and systemd-provided PostgreSQL connection settings.
4. PostgreSQL stores or retrieves rows in `labdb.telemetry.events` on `ubuntu-db.lab.local` (`10.0.21.50:5432`).

The existing JSON request logs and centralized rsyslog pipeline remain separate and unchanged.

## PostgreSQL objects

| Object | Definition / purpose |
|---|---|
| Database | `labdb` |
| Schema | `telemetry`, owned by `postgres` |
| Table | `telemetry.events`, created under `postgres` administration |
| Application role | `lab_api` (non-superuser) |
| Database access | `CONNECT` granted to `lab_api`; default `PUBLIC` database privileges revoked |

### `telemetry.events` structure

```sql
CREATE TABLE IF NOT EXISTS telemetry.events (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    timestamp TIMESTAMPTZ NOT NULL,
    source TEXT NOT NULL,
    event TEXT NOT NULL,
    status TEXT NOT NULL,
    details JSONB NOT NULL DEFAULT '{}'::jsonb
);
```

| Column | Type | Meaning |
|---|---|---|
| `id` | `BIGINT` identity, primary key | Database-generated event identifier |
| `timestamp` | `TIMESTAMPTZ NOT NULL` | Time of event; API requires timezone-aware input and normalizes to UTC |
| `source` | `TEXT NOT NULL` | Originating client/device, e.g. `client-01` |
| `event` | `TEXT NOT NULL` | Event category, e.g. `api_test` |
| `status` | `TEXT NOT NULL` | Event outcome, e.g. `success` |
| `details` | `JSONB NOT NULL DEFAULT '{}'::jsonb` | Event-specific measurements or metadata |

The API validates `schema_version: "1.0"`, but **schema_version is not a database column** in the current design. It is not persisted in the table. The API also enforces maximum lengths for `source` (100), `event` (100), and `status` (50); these length limits are **application-level**, not SQL column constraints.

### Effective application privileges

| Resource | Allowed for `lab_api` | Not allowed |
|---|---|---|
| Database `labdb` | `CONNECT` | No database ownership |
| Schema `telemetry` | `USAGE` | `CREATE` |
| Table `telemetry.events` | `SELECT`, `INSERT` | `UPDATE`, `DELETE` |

The `id` column uses PostgreSQL `GENERATED ALWAYS AS IDENTITY`; the application omits it during INSERT. No separate sequence grant was configured for ordinary identity generation.

## API contract

The existing FastAPI code is maintained in `ansible/applications/lab-api/main.py` and deployed to `/opt/lab-api/main.py`.

### POST `/api/telemetry/events`

Accepts an event and inserts it using parameterized SQL and psycopg's `Jsonb` adapter. Expected success status: **HTTP 201**.

Example request:

```json
{
  "schema_version": "1.0",
  "timestamp": "2026-12-26T12:45:00Z",
  "source": "client-01",
  "event": "api_test",
  "status": "success",
  "details": {"test": "postgresql_insert", "value": 1}
}
```

Verified response:

```json
{"status":"created","id":1}
```

### GET `/api/telemetry/events?limit=10`

Returns the most recent events ordered by descending `id`, with a default limit of 20 and accepted range of 1–100.

Verified response:

```json
{
  "count": 1,
  "events": [
    {
      "id": 1,
      "timestamp": "2026-12-26T12:45:00+00:00",
      "source": "client-01",
      "event": "api_test",
      "status": "success",
      "details": {"test": "postgresql_insert", "value": 1}
    }
  ]
}
```

Both endpoints return HTTP 503 with a generic `Database unavailable` detail for caught psycopg errors. Failure-path behavior has **not yet been tested**.

## Ansible and runtime configuration

| Component | Location / approach |
|---|---|
| Schema, table, grants and assertions | `ansible/playbooks/linux/configure_postgresql_telemetry.yml` |
| FastAPI source | `ansible/applications/lab-api/main.py` |
| Application deployment | `ansible/playbooks/linux/deploy-fastapi.yml` |
| psycopg 3 installation | `ansible/playbooks/linux/install-fastapi-postgresql-driver.yml` |
| Database environment deployment | `ansible/playbooks/linux/configure-fastapi-database-env.yml` |
| systemd unit template | `ansible/templates/linux/lab-api.service.j2` |
| Environment template | `ansible/templates/linux/lab-api-database.env.j2` |
| Deployed environment file | `/etc/lab-api/database.env`, `root:lab-api`, mode `0640` |
| Secret | `vault_postgresql_app_password` in encrypted `inventory/group_vars/all/vault.yml` |

Runtime settings include `PGHOST=ubuntu-db.lab.local`, `PGPORT=5432`, `PGDATABASE=labdb`, `PGUSER=lab_api`, and `PGCONNECT_TIMEOUT=3`; the password is supplied from Vault, not committed as plaintext. systemd loads the environment file for the non-root `lab-api` service. Uvicorn listens on loopback behind Nginx.

The telemetry Ansible playbook verifies schema ownership, checks for table existence, checks the six column names/types, and asserts the required and prohibited privileges. The last check-mode run reported **`changed=0`, `failed=0`**. Its table-creation and assertion tasks are intentionally skipped in check mode, so the last dry run alone is not a full structural audit; earlier live verification passed.

## Verified outcomes

- `telemetry` schema creation and `postgres` ownership assertion passed.
- `telemetry.events` creation and six-column/type check passed.
- `lab_api` privilege assertions passed: schema USAGE, table SELECT/INSERT, no schema CREATE or table UPDATE/DELETE.
- Subsequent Ansible check-mode run proposed no changes.
- FastAPI deployment succeeded; existing `/api/health` and `/api/status` returned HTTP 200.
- From Client-01 via Nginx, POST returned **201 Created**, generated ID **1**.
- From Client-01 via Nginx, GET returned that same event with UTC timestamp and unchanged JSONB details.

## Pending / known limitations

- **API client authentication is not yet implemented.** Do not enable unrestricted automated telemetry submission before protecting the endpoints and applying appropriate request-size/rate limits.
- Existing traffic generators have not yet been updated to submit telemetry to the API.
- Negative-path tests (database outage, authentication failure, malformed payloads, denied permissions) are pending.
- PostgreSQL logging, forwarding, retention, backup/restore, telemetry baselines, and TLS review remain separate pending work.
- Current schema verification checks column names/types but does not fully audit identity, defaults, nullability, primary key, or ownership constraints.
- The API validates schema version 1.0 but does not store it; revisit if mixed-version event storage becomes necessary.

## Safe inspection commands

From `ubuntu-automation` (read-only):

```bash
ansible ubuntu-db -b --become-user postgres \
  -m ansible.builtin.command \
  -a 'psql -d labdb -c "\d+ telemetry.events"' \
  -e ansible_become_password=

ansible-playbook playbooks/linux/configure_postgresql_telemetry.yml \
  -e ansible_become_password= --check --diff
```

From a VLAN 10 client, retrieve a bounded result set:

```bash
curl -s 'http://ubuntu-server.lab.local/api/telemetry/events?limit=10' \
  | python3 -m json.tool
```

This document records verified implementation status, not a claim that the broader telemetry and security roadmap is complete.
