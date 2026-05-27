#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
export $(grep -v '^#' "$SCRIPT_DIR/.env" | xargs)

NETWORK="minio_minio-net"
BUCKET="test-bucket"

docker run --rm --network ${NETWORK} \
  -e MINIO_ROOT_USER="${MINIO_ROOT_USER}" \
  -e MINIO_ROOT_PASSWORD="${MINIO_ROOT_PASSWORD}" \
  --entrypoint sh \
  minio/mc -c "
    mc alias set local1 http://minio-1:9000 \${MINIO_ROOT_USER} \${MINIO_ROOT_PASSWORD}
    mc alias set local2 http://minio-2:9000 \${MINIO_ROOT_USER} \${MINIO_ROOT_PASSWORD}

    PASS=0
    FAIL=0

    assert_eq() {
        desc=\"\$1\"
        expected=\"\$2\"
        actual=\"\$3\"
        if [ \"\$expected\" = \"\$actual\" ]; then
            echo \"  PASS: \${desc}\"
            PASS=\$((PASS + 1))
        else
            echo \"  FAIL: \${desc}\"
            echo \"    expected: '\${expected}'\"
            echo \"    actual:   '\${actual}'\"
            FAIL=\$((FAIL + 1))
        fi
    }

    cleanup() {
        echo ''
        echo 'Cleaning up test objects...'
        mc rm --force local1/${BUCKET}/test-a-to-b.txt 2>/dev/null || true
        mc rm --force local2/${BUCKET}/test-a-to-b.txt 2>/dev/null || true
        mc rm --force local1/${BUCKET}/test-b-to-a.txt 2>/dev/null || true
        mc rm --force local2/${BUCKET}/test-b-to-a.txt 2>/dev/null || true
        mc rm --force local1/${BUCKET}/delete-test.txt 2>/dev/null || true
        mc rm --force local2/${BUCKET}/delete-test.txt 2>/dev/null || true
    }

    trap cleanup EXIT

    echo '=== MinIO Active-Active Replication Test ==='
    echo ''

    echo '--- Test 1: Write to cluster A, read from cluster B ---'
    echo 'writing to minio-1...' | mc pipe local1/${BUCKET}/test-a-to-b.txt
    sleep 3
    RESULT=\$(mc cat local2/${BUCKET}/test-a-to-b.txt 2>/dev/null || echo 'NOT FOUND')
    assert_eq 'A->B replication' 'writing to minio-1...' \"\${RESULT}\"

    echo ''
    echo '--- Test 2: Write to cluster B, read from cluster A ---'
    echo 'writing to minio-2...' | mc pipe local2/${BUCKET}/test-b-to-a.txt
    sleep 3
    RESULT=\$(mc cat local1/${BUCKET}/test-b-to-a.txt 2>/dev/null || echo 'NOT FOUND')
    assert_eq 'B->A replication' 'writing to minio-2...' \"\${RESULT}\"

    echo ''
    echo '--- Test 3: Delete on A propagates to B ---'
    echo 'delete-me' | mc pipe local1/${BUCKET}/delete-test.txt
    sleep 3
    mc rm local1/${BUCKET}/delete-test.txt
    sleep 3
    RESULT=\$(mc cat local2/${BUCKET}/delete-test.txt 2>/dev/null || echo 'DELETED')
    assert_eq 'Delete propagation' 'DELETED' \"\${RESULT}\"

    echo ''
    echo '--- Test 4: Check replication status ---'
    STATUS1=\$(mc replicate status local1/${BUCKET} 2>/dev/null || echo 'no status')
    STATUS2=\$(mc replicate status local2/${BUCKET} 2>/dev/null || echo 'no status')
    echo \"  minio-1 status: \${STATUS1}\"
    echo \"  minio-2 status: \${STATUS2}\"

    echo ''
    echo \"=== Results: \${PASS} passed, \${FAIL} failed ===\"
    if [ \"\${FAIL}\" -eq 0 ]; then
        echo 'All tests passed!'
        exit 0
    else
        echo 'Some tests failed.'
        exit 1
    fi
  "
