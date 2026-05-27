# S3 Active-Active Replication

Two-independent-node bidirectional bucket replication with automatic loop prevention.

Two implementations:

| | MinIO | RustFS |
|---|---|---|
| **Directory** | `minio/` | `rustfs/` |
| **Image** | `minio/minio:latest` | `rustfs/rustfs:latest` |
| **License** | AGPLv3 | Apache 2.0 |
| **Ports (A)** | 9000 (API), 9001 (Console) | 9100 (API), 9101 (Console) |
| **Ports (B)** | 9002 (API), 9003 (Console) | 9102 (API), 9103 (Console) |
| **Volume setup** | Named volumes (auto) | Named volumes + `chown 10001:10001` init containers |

## Architecture

```
┌───────────────────────────────────────────┐
│              Docker Network               │
│                                           │
│  ┌───────────────────┐  two-way bucket    │  ┌───────────────────┐
│  │  Cluster A        │◄──replication────►│  │  Cluster B        │
│  │  node-1           │                    │  │  node-2           │
│  └───────────────────┘                    │  └───────────────────┘
└───────────────────────────────────────────┘
```

Both clusters accept writes directly. Objects are asynchronously replicated in both directions. Replicated objects are tagged internally to prevent loops.

## Quick Start

### MinIO

```bash
cd minio
docker compose up -d
source .env && ./setup-replication.sh
./test-replication.sh
```

### RustFS

```bash
cd rustfs
docker compose up -d
./setup-replication.sh
./test-replication.sh
```

## What Gets Replicated

| | MinIO | RustFS |
|---|---|---|
| Objects (PUT, multipart) | Yes | Yes |
| Object metadata | Yes | Yes |
| Delete markers | Yes | Yes (async, slower) |
| Object tags | Yes | Yes |
| Existing objects | Yes (`existing-objects` flag) | Partial (see notes) |

## What Does NOT Get Replicated

- IAM users and policies (each cluster manages its own)
- Bucket creation (buckets must exist on both sides)
- Configuration changes (replication rules, lifecycle, etc.)

## Test Scripts

Both implementations include automated test scripts that verify:

1. **Write to A, read from B** — confirms A→B replication
2. **Write to B, read from A** — confirms B→A replication
3. **Delete propagation** — verifies delete markers replicate across clusters

Each script runs all `mc` commands in a single container session for reliability.

## Web Consoles

| | MinIO | RustFS |
|---|---|---|
| Cluster A | http://localhost:9001 | http://localhost:9101 |
| Cluster B | http://localhost:9003 | http://localhost:9103 |

Credentials: see respective `.env` files.

## Monitoring Replication

```bash
# MinIO
docker run --rm --network minio_minio-net minio/mc \
  replicate status local1/test-bucket

# RustFS
docker run --rm --network rustfs_rustfs-net minio/mc \
  replicate status local1/test-bucket
```

## Cleanup

```bash
# MinIO
docker compose -f minio/docker-compose.yml down -v

# RustFS
docker compose -f rustfs/docker-compose.yml down -v
```

## Implementation Notes

### MinIO

- Uses `mc replicate add` for replication configuration
- `--replicate 'delete,delete-marker,existing-objects,metadata-sync'` flags
- Health checks at `/minio/health/live` (unauthenticated)
- Failover catch-up works: objects written during outage replicate when target recovers

### RustFS

- Uses `mc replicate add` for replication configuration (S3-compatible, works identically)
- Requires `chown 10001:10001` init containers for data volumes (RustFS runs as UID 10001)
- Health endpoint requires authentication (403 without credentials)
- Delete marker replication is asynchronous and slower than object replication (~10-30s)
- Failover catch-up is limited: objects written while a target is down may not auto-replicate after recovery

## Limitations

| Concern | Details |
|---|---|
| **Conflict resolution** | Last-writer-wins. Simultaneous writes to the same key on both clusters result in both versions persisting, but there is no automatic merge. |
| **IAM not replicated** | Users, groups, and policies must be created on each cluster independently. |
| **Per-bucket configuration** | Replication rules are set per-bucket, not cluster-wide. New buckets must be explicitly added. |
| **Async by default** | Replication is asynchronous (~1-6 second delay for objects). |
| **Versioning required** | Buckets must have versioning enabled. |
| **Single-drive demo** | Uses single-drive mode per node. Production requires 4+ drives with erasure coding. |
