#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
export $(grep -v '^#' "$SCRIPT_DIR/.env" | xargs)

MINIO1="minio-1"
MINIO2="minio-2"
BUCKET="test-bucket"

docker run --rm --network minio_minio-net \
  -e MINIO_ROOT_USER="${MINIO_ROOT_USER}" \
  -e MINIO_ROOT_PASSWORD="${MINIO_ROOT_PASSWORD}" \
  --entrypoint sh \
  minio/mc -c "
    mc alias set local1 http://${MINIO1}:9000 \${MINIO_ROOT_USER} \${MINIO_ROOT_PASSWORD}
    mc alias set local2 http://${MINIO2}:9000 \${MINIO_ROOT_USER} \${MINIO_ROOT_PASSWORD}

    mc mb --with-versioning local1/${BUCKET}

    mc mb --with-versioning local2/${BUCKET}

    mc replicate add local1/${BUCKET} \
      --remote-bucket local2/${BUCKET} \
      --replicate 'delete,delete-marker,existing-objects,metadata-sync'

    mc replicate add local2/${BUCKET} \
      --remote-bucket local1/${BUCKET} \
      --replicate 'delete,delete-marker,existing-objects,metadata-sync'

    echo ''
    echo '=== Replication rules on minio-1 ==='
    mc replicate ls local1/${BUCKET}
    echo ''
    echo '=== Replication rules on minio-2 ==='
    mc replicate ls local2/${BUCKET}
    echo ''
    echo 'Setup complete. Two-way replication is active.'
  "
