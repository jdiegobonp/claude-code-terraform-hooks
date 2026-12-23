#!/usr/bin/env bash
# PostToolUse (Bash|Edit|Write|MultiEdit): one JSON line per successful call in
# .claude/audit/audit.jsonl. File contents are never logged. Redaction is best
# effort. Blocked and failed calls do not reach PostToolUse.
# Never blocks: auditing must not stop work.
set -uo pipefail
trap 'exit 0' EXIT
umask 077

dir=${CLAUDE_PROJECT_DIR:-.}/.claude/audit
command -v jq >/dev/null 2>&1 || { echo "[hook 10] jq not found; call not audited." >&2; exit 0; }

line=$(jq -c '
  def redact:
    gsub("-----BEGIN [A-Z ]*PRIVATE KEY-----[\\s\\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)"; "[REDACTED]")
    | gsub("(AKIA|ASIA)[0-9A-Z]{16}"; "[REDACTED]")
    | gsub("(gh[pousr]_|github_pat_|sk-|xox[abprs]-)[A-Za-z0-9_-]{16,}"; "[REDACTED]")
    | gsub("(?<k>([Bb]earer|[Bb]asic)\\s+)[A-Za-z0-9._~+/=-]{6,}"; "\(.k)[REDACTED]")
    | gsub("(?<k>(password|passwd|secret|token|api[_-]?key|private[_-]?key|access[_-]?key|session[_-]?token)[A-Za-z0-9_-]*(\\\\?[\"\u0027])?\\s*[=:]\\s*)(\\\\\"[^\"\\\\]*\\\\\"|\"[^\"]*\"|\u0027[^\u0027]*\u0027|[^\\s\"\u0027;&|\\\\]+)"; "\(.k)[REDACTED]"; "i")
    | gsub("(?<k>aws_(secret_access_key|session_token|access_key_id)\\s+)[^\\s;&|]+"; "\(.k)[REDACTED]"; "i")
    | gsub("(?<k>--[a-z-]*(password|token|secret|key)\\s+)[^\\s-]\\S*"; "\(.k)[REDACTED]"; "i")
    | gsub("(?<k>(\\s-u|--user)\\s+[^\\s:]+:)\\S+"; "\(.k)[REDACTED]")
    | gsub("(?<k>://[^/:@\\s]+:)[^@/\\s]+@"; "\(.k)[REDACTED]@");
  {
    timestamp: (now | todate),
    session_id: .session_id,
    tool_name: .tool_name,
  }
  + (if .tool_input.command then {command: (.tool_input.command | redact)}
     else {file_path: ((.tool_input.file_path // "") | redact)} end)
  + {cwd: .cwd}
' 2>/dev/null) || { echo "[hook 10] unreadable event; call not audited." >&2; exit 0; }

mkdir -p "$dir" && printf '%s\n' "$line" >>"$dir/audit.jsonl"
exit 0
