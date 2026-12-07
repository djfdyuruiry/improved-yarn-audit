#! /usr/bin/env bash

# Integration test for improved-yarn-audit.
#
# Unlike test/test.sh (which is hermetic and driven by the mock yarn), this
# script installs the real yarn 1 and yarn 4, creates a project for each with
# the latest express installed from the npm registry, and asserts that the
# tool processes the real audit output and reports zero vulnerabilities.
#
# Requires network access to the npm registry. Runs as part of `yarn test`,
# or standalone with:
#
#   yarn test:integration

set -uo pipefail

scriptPath=$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )
toolPath="${scriptPath}/../bin/improved-yarn-audit"

# Bump these as new yarn versions need to be covered
yarn1Version="1.22.22"
yarn4Version="4.9.2"

testFailed=false

workDir="$(mktemp -d)"
trap 'rm -rf "${workDir}"' EXIT

echo "Integration test workspace: ${workDir}"
echo ""

# --- Install the real yarn versions into the workspace ---------------------

echo "Installing yarn ${yarn1Version}..."
npm install --prefix "${workDir}/yarn1" "yarn@${yarn1Version}" \
  --no-audit --no-fund --loglevel=error || exit 1

yarn1Bin="${workDir}/yarn1/node_modules/.bin"

echo "Preparing yarn ${yarn4Version} via corepack..."
mkdir -p "${workDir}/yarn4bin"

# Node.js 25+ no longer ships corepack, so it may not be on PATH at all.
# Fall back to installing it from npm (it is published as a regular package)
# when the system one is missing.
if command -v corepack >/dev/null 2>&1; then
  corepackBin="corepack"
else
  echo "corepack not found on PATH - installing it from npm..."
  npm install --prefix "${workDir}/corepack" corepack \
    --no-audit --no-fund --loglevel=error || exit 1
  corepackBin="${workDir}/corepack/node_modules/.bin/corepack"
fi

"${corepackBin}" prepare "yarn@${yarn4Version}" >/dev/null || exit 1
"${corepackBin}" enable --install-directory "${workDir}/yarn4bin" 2>/dev/null || exit 1

yarn4Bin="${workDir}/yarn4bin"

# --- Create and install a clean project for each yarn version --------------

createProject() {
  local projectDir="$1"
  local projectName="$2"
  local packageManagerField="$3"

  mkdir -p "${projectDir}"

  cat >"${projectDir}/package.json" <<EOF
{
  "name": "${projectName}",
  "version": "1.0.0",
  "license": "MIT",
  "packageManager": "${packageManagerField}",
  "dependencies": {
    "express": "latest"
  }
}
EOF
}

echo ""
echo "Creating yarn 1 project with the latest express..."
createProject "${workDir}/clean-v1" "iya-integration-v1" ""
# The empty packageManager field would be invalid, so remove it for yarn 1
node -e '
  const fs = require("fs")
  const file = process.argv[1]
  const pkg = JSON.parse(fs.readFileSync(file, "utf8"))
  delete pkg.packageManager
  fs.writeFileSync(file, JSON.stringify(pkg, null, 2) + "\n")
' "${workDir}/clean-v1/package.json"

if ! installOutput="$(cd "${workDir}/clean-v1" && "${yarn1Bin}/yarn" install --silent 2>&1)"; then
  echo "${installOutput}"
  echo "yarn 1 install failed"
  exit 1
fi

echo "Creating yarn 4 project with the latest express..."
createProject "${workDir}/clean-v4" "iya-integration-v4" "yarn@${yarn4Version}"

# --no-immutable: yarn 4 defaults to immutable (frozen-lockfile) installs in
# any CI environment (GITHUB_ACTIONS/CI set), which forbids creating a new
# lockfile. These throwaway projects deliberately start without one.
if ! installOutput="$(cd "${workDir}/clean-v4" && PATH="${yarn4Bin}:${PATH}" yarn install --no-immutable --silent 2>&1)"; then
  echo "${installOutput}"
  echo "yarn 4 install failed"
  exit 1
fi

# --- Run the tool against each project -------------------------------------

runAuditCase() {
  local projectName="$1"
  local projectDir="$2"
  local yarnBinDir="$3"

  echo ""
  echo "Running improved-yarn-audit against the ${projectName} project..."

  local output exitCode

  output="$(
    cd "${projectDir}" &&
      PATH="${yarnBinDir}:${PATH}" node "${toolPath}" 2>&1
  )"
  exitCode=$?

  echo "${output}" | grep -E "Detected yarn|Found [0-9]+ vulnerabilities" || true

  if [ "${exitCode}" -ne 0 ]; then
    echo "✗ TEST FAILURE: ${projectName}: expected exit code 0, got ${exitCode}"
    echo "${output}"
    testFailed=true
    return
  fi

  if ! echo "${output}" | grep -q "Found 0 vulnerabilities"; then
    echo "✗ TEST FAILURE: ${projectName}: expected \"Found 0 vulnerabilities\" in the report"
    testFailed=true
    return
  fi

  echo "✔ ${projectName}: latest express has no advisories and exit code is 0"
}

runAuditCase "yarn 1" "${workDir}/clean-v1" "${yarn1Bin}"
runAuditCase "yarn 4" "${workDir}/clean-v4" "${yarn4Bin}"

echo ""

if [ "${testFailed}" == true ]; then
  echo "Integration Test Result: FAILURE"
  echo "There were integration test failures"

  exit 1
else
  echo "Integration Test Result: PASS"
fi