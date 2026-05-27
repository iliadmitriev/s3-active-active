#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
export $(grep -v '^#' "$SCRIPT_DIR/.env" | xargs)

BUCKET="test-bucket"
NETWORK="rustfs_rustfs-net"

echo "=== Setting up RustFS Two-Way Replication ==="
echo ""

docker run --rm --network ${NETWORK} \
  -e RUSTFS_ACCESS_KEY="${RUSTFS_ACCESS_KEY}" \
  -e RUSTFS_SECRET_KEY="${RUSTFS_SECRET_KEY}" \
  --entrypoint sh \
  minio/mc -c "
    mc alias set local1 http://rustfs-1:9000 \${RUSTFS_ACCESS_KEY} \${RUSTFS_SECRET_KEY}
    mc alias set local2 http://rustfs-2:9000 \${RUSTFS_ACCESS_KEY} \${RUSTFS_SECRET_KEY}

    echo 'Creating bucket on rustfs-1 with versioning...'
    mc mb --with-versioning local1/${BUCKET}

    echo 'Creating bucket on rustfs-2 with versioning...'
    mc mb --with-versioning local2/${BUCKET}

    echo ''
    echo 'Configuring replication: rustfs-1 -> rustfs-2 ...'
    mc replicate add local1/${BUCKET} \
      --remote-bucket local2/${BUCKET} \
      --replicate 'delete,delete-marker,existing-objects,metadata-sync'

    echo ''
    echo 'Configuring replication: rustfs-2 -> rustfs-1 ...'
    mc replicate add local2/${BUCKET} \
      --remote-bucket local1/${BUCKET} \
      --replicate 'delete,delete-marker,existing-objects,metadata-sync'

    echo ''
    echo '=== Replication rules on rustfs-1 ==='
    mc replicate ls local1/${BUCKET}
    echo ''
    echo '=== Replication rules on rustfs-2 ==='
    mc replicate ls local2/${BUCKET}
    echo ''
    echo 'Setup complete. Two-way replication is active.'
  "
