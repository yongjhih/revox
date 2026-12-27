#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COVERAGE_DIR="$ROOT_DIR/coverage"
OUT_DIR="${COVPAGES_OUT:-$ROOT_DIR/docs/covpages}"
GENERATE_COVPAGES="${GENERATE_COVPAGES:-1}"

mkdir -p "$COVERAGE_DIR"
rm -f "$COVERAGE_DIR/lcov.info" "$COVERAGE_DIR/web.lcov" "$COVERAGE_DIR/swift.lcov"

echo "==> 1. Running Webapp Remote unit tests with V8 LCOV coverage..."
(
  cd "$ROOT_DIR/web"
  npm run test:coverage
)
if [ -f "$ROOT_DIR/web/coverage/lcov.info" ]; then
  # Normalize SF paths to repo-relative web/...
  sed 's|^SF:src/|SF:web/src/|' "$ROOT_DIR/web/coverage/lcov.info" > "$COVERAGE_DIR/web.lcov"
fi

echo "==> 2. Running Swift ReVoxCore unit tests with LLVM code coverage..."
if command -v swift >/dev/null 2>&1; then
  (
    cd "$ROOT_DIR/ios"
    swift test --enable-code-coverage
    BIN_PATH="$(swift build --show-bin-path)"
    PROFDATA="$BIN_PATH/codecov/default.profdata"
    TEST_BIN=""
    for candidate in \
      "$BIN_PATH/ReVoxCoreTests.xctest/Contents/MacOS/ReVoxCoreTests" \
      "$BIN_PATH/ReVoxCorePackageTests.xctest/Contents/MacOS/ReVoxCorePackageTests" \
      "$BIN_PATH/ReVoxCorePackageTests.xctest" \
      "$BIN_PATH/ReVoxCoreTests.xctest"; do
      if [ -f "$candidate" ]; then
        TEST_BIN="$candidate"
        break
      fi
    done

    if [ -f "$PROFDATA" ] && [ -f "$TEST_BIN" ]; then
      if command -v xcrun >/dev/null 2>&1; then
        LLVM_COV=(xcrun llvm-cov)
      else
        LLVM_COV=(llvm-cov)
      fi
      "${LLVM_COV[@]}" export "$TEST_BIN" \
        -instr-profile="$PROFDATA" \
        -format=lcov \
        -ignore-filename-regex='.build|Tests/' \
        > "$COVERAGE_DIR/swift.raw.lcov"
      sed "s|^SF:$ROOT_DIR/|SF:|" "$COVERAGE_DIR/swift.raw.lcov" > "$COVERAGE_DIR/swift.lcov"
      rm -f "$COVERAGE_DIR/swift.raw.lcov"
    fi
  )
fi

echo "==> 3. Merging LCOV reports into coverage/lcov.info..."
: > "$COVERAGE_DIR/lcov.info"
[ -s "$COVERAGE_DIR/web.lcov" ] && cat "$COVERAGE_DIR/web.lcov" >> "$COVERAGE_DIR/lcov.info"
[ -s "$COVERAGE_DIR/swift.lcov" ] && cat "$COVERAGE_DIR/swift.lcov" >> "$COVERAGE_DIR/lcov.info"

if [ ! -s "$COVERAGE_DIR/lcov.info" ]; then
  echo "ERROR: No LCOV coverage data generated." >&2
  exit 1
fi

echo "Merged LCOV written to $COVERAGE_DIR/lcov.info ($(wc -l < "$COVERAGE_DIR/lcov.info") lines)"

if [ "$GENERATE_COVPAGES" = "1" ]; then
  echo "==> 4. Generating covpages static report at $OUT_DIR..."
  COVPAGES_BIN="${COVPAGES_BIN:-}"
  if [ -z "$COVPAGES_BIN" ]; then
    if command -v covpages >/dev/null 2>&1; then
      COVPAGES_BIN="$(command -v covpages)"
    else
      COVPAGES_TMP="/tmp/revox-covpages-cli"
      if [ ! -f "$COVPAGES_TMP/bin/covpages.js" ]; then
        rm -rf "$COVPAGES_TMP"
        git clone --depth 1 https://github.com/yongjhih/covpages.git "$COVPAGES_TMP"
        (cd "$COVPAGES_TMP" && npm ci --ignore-scripts && npm run build)
      fi
      COVPAGES_BIN="node $COVPAGES_TMP/bin/covpages.js"
    fi
  fi

  COMMIT_SHA="$(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || echo "0000000000000000000000000000000000000000")"
  BRANCH_NAME="$(git -C "$ROOT_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "main")"
  COMMIT_MSG="$(git -C "$ROOT_DIR" log -1 --pretty=%s 2>/dev/null || echo "Local coverage snapshot")"

  mkdir -p "$OUT_DIR"
  # shellcheck disable=SC2086
  $COVPAGES_BIN generate \
    --input "$COVERAGE_DIR/lcov.info" \
    --output "$OUT_DIR" \
    --commit "$COMMIT_SHA" \
    --branch "$BRANCH_NAME" \
    --message "$COMMIT_MSG" \
    --repo "yongjhih/revox" \
    --title "ReVox Coverage" \
    --base-url "/revox/covpages/" \
    --save-raw \
    --mcp

  if [ -f "$OUT_DIR/badge.svg" ]; then
    cp "$OUT_DIR/badge.svg" "$(dirname "$OUT_DIR")/badge.svg"
  fi
  touch "$(dirname "$OUT_DIR")/.nojekyll"
  echo "covpages generated successfully at $OUT_DIR"
fi
