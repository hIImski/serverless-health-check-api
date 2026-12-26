#!/usr/bin/env bash
# Collects the Lambda code and its locked dependencies in lambda/build. Terraform makes the zip file.
set -euo pipefail
cd "$(dirname "$0")"

rm -rf build
uv export --quiet --locked --no-dev --no-emit-project |
  uv pip install --quiet --requirement - --require-hashes --target build \
    --only-binary :all: --python-version 3.14 --python-platform aarch64-manylinux_2_28
cp health_check.py build/
