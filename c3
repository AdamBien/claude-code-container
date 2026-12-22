#!/bin/zsh
token=$(security find-generic-password -s claude-code-oauth -w) || exit 1
mount=() dir=()
if [[ -n $C3_DIR ]]; then
  mount+=(--mount "type=bind,source=${C3_DIR:A},target=${C3_DIR:A},readonly")
  dir+=(--add-dir "${C3_DIR:A}")
fi
if [[ -n $C3_A2A ]]; then
  mount+=(-v "${C3_A2A:A}:${C3_A2A:A}")
  dir+=(--add-dir "${C3_A2A:A}")
fi
container run --rm -it \
-c 8 -m 32G \
-v "$PWD:$PWD" -w "$PWD" \
-v "$HOME/.c3:/root/.claude" \
--mount "type=bind,source=$HOME/.claude/skills,target=/root/.claude/skills,readonly" \
"${mount[@]}" \
-e CLAUDE_CODE_OAUTH_TOKEN="$token" \
claude-code-container claude --dangerously-skip-permissions "${dir[@]}" "$@"
