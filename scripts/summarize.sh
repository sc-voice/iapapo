#!/bin/sh
# Summarizes a Markdown file with Apple's on-device model via `fm`.
# Mirrors VACore: the YAML front matter is dropped, the body is summarized
# greedily, and the prompt matches LLMProvider.summaryPrompt.
# Usage: scripts/summarize.sh <file.md>
set -e

if [ $# -ne 1 ]; then
  echo "usage: $0 <file.md>" >&2
  exit 2
fi
if [ ! -f "$1" ]; then
  echo "summarize: no such file: $1" >&2
  exit 1
fi

# Body = everything after the second `---` line (the front matter closes there).
body=$(awk '
  /^---[[:space:]]*$/ && c < 2 { c++; next }
  c >= 2 || (c == 0 && !/^---[[:space:]]*$/) { print }
' "$1")

prompt="Summarize the following text in 3 simple sentences, omitting data:

$body"

fm respond -g "$prompt" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g'
