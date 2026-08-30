#!/bin/bash

set -euo pipefail

readonly ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
readonly QT6_QMLTESTRUNNER=/usr/lib/qt6/bin/qmltestrunner

if [[ -n ${QMLTESTRUNNER:-} ]]; then
  qml_test_runner=$QMLTESTRUNNER
elif [[ -x $QT6_QMLTESTRUNNER ]]; then
  qml_test_runner=$QT6_QMLTESTRUNNER
else
  qml_test_runner=$(command -v qmltestrunner || true)
fi

if [[ -z $qml_test_runner ]]; then
  echo "Qt 6 qmltestrunner is required." >&2
  exit 1
fi

qmllint \
  "$ROOT_DIR/TextPolish.qml" \
  "$ROOT_DIR/TextPolishChangePreview.qml" \
  "$ROOT_DIR/TextPolishKeyRouter.qml" \
  "$ROOT_DIR/tests/qml/tst_logic.qml" \
  "$ROOT_DIR/tests/qml/tst_keyboard.qml"
bash -n "$ROOT_DIR/text-polish"
bash -n "$ROOT_DIR/tests/security.sh" "$ROOT_DIR/tests/menu.sh" "$ROOT_DIR/tests/ui-smoke.sh"
"$ROOT_DIR/tests/security.sh"
"$ROOT_DIR/tests/menu.sh"

env \
  QT_QPA_PLATFORM=offscreen \
  QT_QPA_PLATFORMTHEME= \
  QT_QUICK_BACKEND=software \
  "$qml_test_runner" \
  -input "$ROOT_DIR/tests/qml" \
  -import "$ROOT_DIR"

if [[ ${RUN_LIVE_UI_TESTS:-0} == 1 ]]; then
  "$ROOT_DIR/tests/ui-smoke.sh"
fi

printf 'All Text Polish tests passed.\n'
