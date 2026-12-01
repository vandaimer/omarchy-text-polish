#!/bin/bash

set -euo pipefail

readonly ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
readonly HELPER="$ROOT_DIR/text-polish"
fixture=$(mktemp -d /tmp/omarchy-text-polish-test.XXXXXX)
trap 'rm -rf -- "$fixture"' EXIT

mkdir -p "$fixture/bin" "$fixture/state"

cat >"$fixture/bin/omarchy-default-agent" <<'SCRIPT'
#!/bin/bash
printf '%s\n' "${MOCK_AGENT:?}"
SCRIPT

cat >"$fixture/bin/mise" <<'SCRIPT'
#!/bin/bash
[[ ${1:-} == "which" ]]
printf '%s\n' "${MOCK_AGENT_BIN:?}"
SCRIPT

cat >"$fixture/bin/wl-copy" <<'SCRIPT'
#!/bin/bash
cat >"${MOCK_COPY_FILE:?}"
SCRIPT

cat >"$fixture/bin/wl-paste" <<'SCRIPT'
#!/bin/bash
if [[ ${MOCK_CLIPBOARD_BYTES:-0} -gt 0 ]]; then
  head -c "$MOCK_CLIPBOARD_BYTES" /dev/zero | tr '\0' x
else
  printf '%s' "${MOCK_CLIPBOARD:-}"
fi
SCRIPT

cat >"$fixture/bin/mock-agent" <<'SCRIPT'
#!/bin/bash
set -euo pipefail

printf '%s\n' "$*" >"${MOCK_ARGV_FILE:?}"
prompt_file=""
previous=""
for argument in "$@"; do
  if [[ $previous == "--prompt-file" ]]; then
    prompt_file=$argument
    break
  fi
  previous=$argument
done

if [[ -n $prompt_file ]]; then
  cat "$prompt_file" >"${MOCK_PROMPT_FILE:?}"
else
  cat >"${MOCK_PROMPT_FILE:?}"
fi

if [[ ${MOCK_OUTPUT_BYTES:-0} -gt 0 ]]; then
  head -c "$MOCK_OUTPUT_BYTES" /dev/zero | tr '\0' y
else
  printf '%s' "${MOCK_OUTPUT:-Polished text}"
fi
SCRIPT

chmod +x "$fixture/bin/"*

export PATH="$fixture/bin:$PATH"
export MOCK_ARGV_FILE="$fixture/state/argv"
export MOCK_PROMPT_FILE="$fixture/state/prompt"
export MOCK_COPY_FILE="$fixture/state/copied"
export MOCK_OUTPUT="Polished text"

frame() {
  local value=$1
  local LC_ALL=C
  printf '%s\n%s' "${#value}" "$value"
}

secret="private-text-$RANDOM-ação"
run_copy_marker="unchanged-$RANDOM"
printf '%s' "$run_copy_marker" >"$MOCK_COPY_FILE"

agents=(codex claude opencode gemini copilot crush grok omp pi)
for agent in "${agents[@]}"; do
  ln -s mock-agent "$fixture/bin/$agent"
done

[[ $(MOCK_AGENT=codex "$HELPER" --agent) == $'codex\tCodex' ]]

mkdir "$fixture/legacy-bin"
ln -s ../bin/omarchy-default-agent ../bin/mise "$fixture/legacy-bin/"
[[ $(PATH="$fixture/legacy-bin" MOCK_AGENT=codex MOCK_AGENT_BIN="$fixture/bin/mock-agent" \
  "$HELPER" --agent) == $'codex\tCodex' ]]

for agent in "${agents[@]}"; do
  export MOCK_AGENT=$agent
  : >"$MOCK_ARGV_FILE"
  : >"$MOCK_PROMPT_FILE"
  output=$(frame "$secret" | "$HELPER" --run fix)

  [[ $output == "$MOCK_OUTPUT" ]]
  ! grep -Fq "$secret" "$MOCK_ARGV_FILE"
  grep -Fq "$secret" "$MOCK_PROMPT_FILE"
  grep -Fq "Keep each sentence's time frame internally consistent" "$MOCK_PROMPT_FILE"
  [[ $(<"$MOCK_COPY_FILE") == "$run_copy_marker" ]]

  if [[ $agent == codex ]]; then
    grep -Fq 'model_reasoning_effort="low"' "$MOCK_ARGV_FILE"
    grep -Fq 'model_verbosity="low"' "$MOCK_ARGV_FILE"
  fi
done

copy_secret=$'copy-'"$secret"$'\nsecond line'
frame "$copy_secret" | "$HELPER" --copy
[[ $(<"$MOCK_COPY_FILE") == "$copy_secret" ]]

set +e
printf 'invalid\ntext' | "$HELPER" --copy >"$fixture/state/invalid-frame.out" 2>"$fixture/state/invalid-frame.err"
invalid_frame_status=$?
printf '5\nabc' | "$HELPER" --copy >"$fixture/state/short-frame.out" 2>"$fixture/state/short-frame.err"
short_frame_status=$?
set -e
[[ $invalid_frame_status -ne 0 ]]
grep -Fq "Could not read the Text frame" "$fixture/state/invalid-frame.err"
[[ $short_frame_status -ne 0 ]]
grep -Fq "Could not read Text" "$fixture/state/short-frame.err"

export MOCK_CLIPBOARD="clipboard-$secret"
export MOCK_CLIPBOARD_BYTES=0
clipboard_output=$("$HELPER" --clipboard)
[[ $clipboard_output == "$MOCK_CLIPBOARD" ]]

set +e
{
  printf '16385\n'
  head -c 16385 /dev/zero | tr '\0' z
} | "$HELPER" --run fix >"$fixture/state/oversize-input.out" 2>"$fixture/state/oversize-input.err"
input_status=$?
set -e
[[ $input_status -ne 0 ]]
grep -Fq "exceeds the 16 KiB limit" "$fixture/state/oversize-input.err"

export MOCK_CLIPBOARD_BYTES=16385
set +e
"$HELPER" --clipboard >"$fixture/state/oversize-clipboard.out" 2>"$fixture/state/oversize-clipboard.err"
clipboard_status=$?
set -e
[[ $clipboard_status -ne 0 ]]
grep -Fq "exceeds the 16 KiB limit" "$fixture/state/oversize-clipboard.err"

export MOCK_CLIPBOARD_BYTES=0
export MOCK_AGENT=codex
export MOCK_OUTPUT_BYTES=65537
set +e
frame "$secret" | "$HELPER" --run fix >"$fixture/state/oversize-output.out" 2>"$fixture/state/oversize-output.err"
output_status=$?
set -e
[[ $output_status -ne 0 ]]
grep -Fq "output exceeded the safety limit" "$fixture/state/oversize-output.err"
[[ ! -s $fixture/state/oversize-output.out ]]

printf 'Security transport and limit tests passed.\n'
