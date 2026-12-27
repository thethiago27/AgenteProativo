#!/bin/bash
# Confere triagem, login, uso do plano e GitHub. Não gasta limite do plano.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/_xcode.sh
swift run --quiet diagnostico
