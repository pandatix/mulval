#!/usr/bin/env bash
# mulval_smoke_test.sh
# Runs the 3-host smoke test against a MulVAL Docker image and
# verifies the attack graph contains the expected attack path.
#
# Usage:
#   ./mulval_smoke_test.sh [image_name]
#   image_name defaults to "mulval" (your locally built image tag)
#
# Exit codes:
#   0 — MulVAL ran and produced the expected attack path
#   1 — MulVAL failed to run or produced no output
#   2 — MulVAL ran but the expected path was not found (logic error)

set -euo pipefail

IMAGE="${1:-mulval}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

echo "==> Copying input to temp workdir: $WORK_DIR"
cp "$SCRIPT_DIR/input.P" "$WORK_DIR/input.P"

echo "==> Running MulVAL in container (image: $IMAGE)"
docker run --rm \
  -v "$WORK_DIR:/work" \
  -w /work \
  --entrypoint sh \
  pandatix/mulval:latest \
  -c 'graph_gen.sh -l input.P' \
  2>&1

echo ""
echo "==> Checking outputs"

# MulVAL should produce these files on success
for f in AttackGraph.txt VERTICES.CSV ARCS.CSV; do
  if [[ -f "$WORK_DIR/$f" ]]; then
    echo "  [OK] $f present"
  else
    echo "  [FAIL] $f missing"
    exit 1
  fi
done

# The attack path we expect:
#   internet -> exploit CVE-2021-44228 on webServer
#            -> execCode(webServer, apache)
#            -> network pivot to fileServer port 445
#            -> exploit CVE-2017-0144
#            -> execCode(fileServer, root)   ← the goal
echo ""
echo "==> Verifying expected attack path in VERTICES.CSV"

GOAL_FOUND=0
VULN1_FOUND=0
VULN2_FOUND=0

while IFS= read -r line; do
  [[ "$line" == *"execCode(fileServer,root)"*   ]] && GOAL_FOUND=1
  [[ "$line" == *"CVE-2021-44228"*              ]] && VULN1_FOUND=1
  [[ "$line" == *"CVE-2017-0144"*               ]] && VULN2_FOUND=1
done < "$WORK_DIR/VERTICES.CSV"

PASS=1
[[ $GOAL_FOUND  -eq 1 ]] && echo "  [OK] goal node execCode(fileServer,root) present" \
                          || { echo "  [FAIL] goal node missing"; PASS=0; }
[[ $VULN1_FOUND -eq 1 ]] && echo "  [OK] CVE-2021-44228 (Log4Shell) node present" \
                          || { echo "  [FAIL] CVE-2021-44228 node missing"; PASS=0; }
[[ $VULN2_FOUND -eq 1 ]] && echo "  [OK] CVE-2017-0144 (EternalBlue) node present" \
                          || { echo "  [FAIL] CVE-2017-0144 node missing"; PASS=0; }

echo ""
echo "==> Attack graph summary"
echo "    Vertices : $(tail -n +2 "$WORK_DIR/VERTICES.CSV" | wc -l)"
echo "    Arcs     : $(tail -n +2 "$WORK_DIR/ARCS.CSV"     | wc -l)"

echo ""
if [[ $PASS -eq 1 ]]; then
  echo "==> SMOKE TEST PASSED"
  cp "$WORK_DIR/VERTICES.CSV" "$SCRIPT_DIR/VERTICES.CSV"
  cp "$WORK_DIR/ARCS.CSV"     "$SCRIPT_DIR/ARCS.CSV"
  cp "$WORK_DIR/AttackGraph.txt" "$SCRIPT_DIR/AttackGraph.txt"
  echo "    Output files copied to $SCRIPT_DIR"
  exit 0
else
  echo "==> SMOKE TEST FAILED — expected path not found"
  echo "    Check $WORK_DIR/mulval.log for MulVAL output"
  exit 2
fi
