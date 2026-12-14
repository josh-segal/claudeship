#!/bin/bash
#
# block-dangerous-commands.sh — PreToolUse hook for Bash commands
#
# Blocks dangerous shell commands before they execute.
# Strips heredoc payload bodies so prose mentioning blocked commands is not flagged,
# and allows `git push --force-with-lease`.
# Exit 2 = block (Claude sees stderr as reason).
# Exit 0 = allow.
#

if ! read -r -t 5 INPUT && [ -z "$INPUT" ]; then
    echo "[$(date '+%H:%M:%S.%3N')] $(basename "$0"): stdin read timed out" >> /tmp/claude-notifier.log
    exit 0
fi

COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null)

if [ -z "$COMMAND" ]; then
    exit 0
fi

# Strip heredoc body lines so text payloads (e.g. commit messages, markdown notes) are not matched.
STRIPPED=$(printf '%s\n' "$COMMAND" | awk '
BEGIN { delim = "" }
delim != "" {
    line = $0
    sub(/^\t+/, "", line)
    if (line == delim) { delim = "" }
    next
}
{
    print
    if (match($0, /<<-?[ \t]*'\''?[A-Za-z_][A-Za-z0-9_]*'\''?|<<-?[ \t]*"[A-Za-z_][A-Za-z0-9_]*"/)) {
        tok = substr($0, RSTART, RLENGTH)
        sub(/^<<-?[ \t]*/, "", tok)
        gsub(/^['\''"]|['\''"]$/, "", tok)
        delim = tok
    }
}')

# Remove --force-with-lease before checking for plain --force / -f.
CHECK_CMD=$(printf '%s\n' "$STRIPPED" | sed -E 's/--force-with-lease(=[^[:space:]]+)?//g')

PATTERNS=(
    'rm[[:space:]]+-rf[[:space:]]+/'
    'rm[[:space:]]+-rf[[:space:]]+\*'
    'mkfs\.'
    'dd[[:space:]]+if='
    'chmod[[:space:]]+-R[[:space:]]+777[[:space:]]+/'
    '>[[:space:]]*/dev/sd[a-z]'
    'curl.*\|[[:space:]]*(ba)?sh'
    'wget.*\|[[:space:]]*(ba)?sh'
    'git[[:space:]]+push([[:space:]]+.*)?[[:space:]]-f([[:space:]]|$)'
    'git[[:space:]]+push([[:space:]]+.*)?[[:space:]]--force([[:space:]]|$)'
    'git[[:space:]]+reset[[:space:]]+--hard'
    'git[[:space:]]+branch[[:space:]]+-D'
    '(^|[;|&])[[:space:]]*sudo[[:space:]]+'
)

for pattern in "${PATTERNS[@]}"; do
    if printf '%s\n' "$CHECK_CMD" | grep -qE "$pattern"; then
        echo "BLOCKED: Command matches dangerous pattern '$pattern'." >&2
        exit 2
    fi
done

exit 0
