#! /usr/bin/env bash
scriptPath=$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )

# Put the mock `yarn` binary at the front of PATH so improved-yarn-audit never
# calls a real yarn audit. The mock reports advisories from the fixtures in
# test/mocks/fixtures, selected by the sentinel comment in yarn.lock (see
# test/mocks/bin/yarn for details).
export PATH="${scriptPath}/mocks/bin:${PATH}"

testFailed=false

testExitCode() {
  expectedExitCode="$2"
  actualExitCode="$3"
  test="When ${1} then exit code is ${expectedExitCode}"

  printf "\n"

  if [ "${actualExitCode}" -eq "${expectedExitCode}" ]; then
    printf "✔"
  else
    printf "Expected error code: ${expectedExitCode} - Recieved error code: ${actualExitCode}\n"
    printf "✗"

    testFailed=true
  fi

  printf " ${test}\n\n"

  rm -f .iyarc
}

callIya() {
  "${scriptPath}/../bin/improved-yarn-audit" -r "$@"
}

useFixtureProject() {
  # Copies the fixture project ($1: "vunerable" or "huge") into the working
  # directory. The mock yarn binary picks its audit fixture from the sentinel
  # comment at the top of the copied yarn.lock.
  cp "${scriptPath}/${1}-package.json" package.json
  cp "${scriptPath}/${1}-yarn.lock" yarn.lock
}

clearFixtureProject() {
  rm -f package.json yarn.lock .iyarc
}

runTests() {
  pushd "$(mktemp -d)" || {
    echo "Failed to create tmp dir"
    exit 1
  }

  useFixtureProject vunerable

  # test 1
  callIya
  testExitCode "vulnerabilities are present and nothing is excluded" "12" "$?"

  # test 2
  excludedAdvisories=$(<${scriptPath}/mocks/test-2.args)
  callIya -e "${excludedAdvisories}"
  testExitCode "vulnerabilities are present and they are excluded on the command line" "0" "$?"

  # test 3
  touch .iyarc
  cp ${scriptPath}/mocks/test-3.iyarc .iyarc
  callIya
  testExitCode "vulnerabilities are present and they are excluded in .iyarc" "0" "$?"

  # test 4
  touch .iyarc
  cp ${scriptPath}/mocks/test-4.iyarc .iyarc
  callIya
  testExitCode "they are excluded in .iyarc file with comments" "0" "$?"

  # test 5
  rm -f .iyarc
  touch .iyarc
  cp ${scriptPath}/mocks/test-5.iyarc .iyarc
  callIya -e GHSA-3fw8-66wf-pr7m,GHSA-42xw-2xvc-qx8m,GHSA-f9cm-p3w6-xvr3,GHSA-gpvr-g6gh-9mc2
  testExitCode "vulnerabilities are present and they are excluded in .iyarc but exclusions are in the command line" "8" "$?"

  # test 6
  rm -f .iyarc
  touch .iyarc
  cp ${scriptPath}/mocks/test-6.iyarc .iyarc
  callIya -i
  testExitCode "dev dependencies flag is present then dev vulnerabilities are ignored" "9" "$?"

  # test 7
  callIya -s moderate
  testExitCode "min severity is moderate" "11" "$?"

  # test 8
  callIya -s high
  testExitCode "min severity is high" "7" "$?"

  # test 9
  callIya -s moderate -e GHSA-42xw-2xvc-qx8m,GHSA-4w2v-q235-vp99,GHSA-cph5-m8f7-6c5x,GHSA-crvj-3gj9-gm2p,GHSA-f9cm-p3w6-xvr3,GHSA-gpvr-g6gh-9mc2,GHSA-gqgv-6jq5-jjj9,GHSA-jjv7-qpx3-h62q,GHSA-wrvr-8mpx-r7pp,GHSA-hrpp-h998-j3pp,GHSA-rch9-xh7r-mqgw
  testExitCode "they are excluded on the command line and min severity is moderate" "0" "$?"

  # test 10
  callIya -s high -e GHSA-42xw-2xvc-qx8m,GHSA-4w2v-q235-vp99,GHSA-crvj-3gj9-gm2p,GHSA-gqgv-6jq5-jjj9,GHSA-jjv7-qpx3-h62q,GHSA-hrpp-h998-j3pp,GHSA-rch9-xh7r-mqgw
  testExitCode "they are excluded on the command line and min severity is high" "0" "$?"

  # test 11
  rm -f .iyarc
  touch .iyarc
  cp ${scriptPath}/mocks/test-11.iyarc .iyarc
  callIya -s moderate
  testExitCode "they are excluded in .iyarc and min severity is moderate" "0" "$?"

  # test 12
  rm -f .iyarc
  touch .iyarc
  cp ${scriptPath}/mocks/test-12.iyarc .iyarc
  callIya -s high
  testExitCode "they are excluded in .iyarc and min severity is high" "0" "$?"

  # test 13
  useFixtureProject huge

  rm -f .iyarc
  touch .iyarc
  cp ${scriptPath}/mocks/test-13.iyarc .iyarc
  callIya -s high
  testExitCode "the package JSON has a large number of dependencies" "0" "$?"

  useFixtureProject vunerable

  # test 14
  excludedAdvisories=$(<${scriptPath}/mocks/test-14.args)
  callIya -e "${excludedAdvisories},9999,1234"
  testExitCode "some of the exclusions passed via cli are missing" "0" "$?"

  # test 15
  rm -f .iyarc
  touch .iyarc
  cp ${scriptPath}/mocks/test-15.iyarc .iyarc
  callIya
  testExitCode "some of the exclusions passed via .iyarc are missing" "0" "$?"

  # test 16
  rm -f .iyarc
  excludedAdvisories=$(<${scriptPath}/mocks/test-16.args)
  callIya -e "${excludedAdvisories}" -f
  testExitCode "some of the exclusions passed via cli are missing and --fail-on-missing-exclusions is passed" "2" "$?"

  # test 17
  rm -f .iyarc
  touch .iyarc
  cp ${scriptPath}/mocks/test-17.iyarc .iyarc
  callIya -f
  testExitCode "some of the exclusions passed via .iyarc are missing and --fail-on-missing-exclusions is passed" "1" "$?"

  # tests 22-32 exercise the yarn 4 (berry) dialect. The mock yarn reports
  # version 4 and emits berry-shaped `yarn npm audit --json` output for the
  # same advisory set, so the expected exit codes match the yarn 1 tests

  useFixtureProject vunerable-berry

  # test 22
  callIya
  testExitCode "yarn 4: vulnerabilities are present and nothing is excluded" "12" "$?"

  # test 23
  excludedAdvisories=$(<${scriptPath}/mocks/test-2.args)
  callIya -e "${excludedAdvisories}"
  testExitCode "yarn 4: vulnerabilities are present and they are excluded on the command line" "0" "$?"

  # test 24
  callIya -i
  testExitCode "yarn 4: dev dependencies flag is present then dev vulnerabilities are ignored" "9" "$?"

  # test 25
  callIya -s moderate
  testExitCode "yarn 4: min severity is moderate" "11" "$?"

  # test 26
  callIya -s high
  testExitCode "yarn 4: min severity is high" "7" "$?"

  # test 27
  callIya -e 3,8,28,29,535,880,1469,1594
  testExitCode "yarn 4: npm advisory ids can be excluded on the command line" "4" "$?"

  # test 28
  rm -f .iyarc
  touch .iyarc
  cp ${scriptPath}/mocks/test-17.iyarc .iyarc
  callIya -f
  testExitCode "yarn 4: some of the exclusions passed via .iyarc are missing and --fail-on-missing-exclusions is passed" "1" "$?"

  # test 29
  callIya -q -of yarn-json -op berry-report.ndjson
  testExitCode "yarn 4: a yarn-json report is produced" "12" "$?"

  advisoryLineCount=$(grep -c '"type":"auditAdvisory"' berry-report.ndjson)
  summaryLineCount=$(grep -c '"type":"auditSummary"' berry-report.ndjson)

  if [ "${advisoryLineCount}" != "12" ] || [ "${summaryLineCount}" != "1" ]; then
    echo "✗ TEST FAILURE: Expected 12 auditAdvisory lines and 1 auditSummary line in the yarn-json report - got ${advisoryLineCount} and ${summaryLineCount}"
    testFailed=true
  fi

  # test 30
  callIya --yarn-major 1
  testExitCode "yarn 4: --yarn-major 1 forces the yarn 1 command which yarn 4 rejects" "1" "$?"

  # test 31
  callIya --yarn-major 3
  testExitCode "yarn 4: --yarn-major with an unsupported version is rejected" "1" "$?"

  # test 32
  useFixtureProject unsupported
  callIya
  testExitCode "yarn 2 is rejected as an unsupported version" "1" "$?"

  # tests 18-21 run without a fixture project so the mock reports no
  # advisories at all

  clearFixtureProject

  # test 18
  expectedVersion="$(printf '%s' "$(grep '"version": ' "${scriptPath}/../package.json" | cut -d '"' -f 4)")"

  outputVersion=$(callIya -v 2>&1)
  testExitCode "--version is passed" "1" "$?"

  if [ "${outputVersion}" != "${expectedVersion}" ]; then
    echo "✗ TEST FAILURE: Incorrect version was output: ${outputVersion} - Expected: ${expectedVersion}"
    testFailed=true
  fi

  # test 19
  callIya -h
  testExitCode "--help is passed" "1" "$?"

  # test 20
  callIya -d
  testExitCode "--debug is passed" "0" "$?"

  # test 21
  rm -f .iyarc
  touch .iyarc
  cp ${scriptPath}/mocks/test-21.iyarc .iyarc
  callIya
  testExitCode ".iyarc contains no exclusions" "0" "$?"

  popd
}

runTests

if [ "${testFailed}" == true ]; then
  echo "Test Result: FAILURE"
  echo "There were test failures"

  exit 1
else
  echo "Test Result: PASS"
fi