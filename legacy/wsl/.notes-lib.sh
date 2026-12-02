#!/usr/bin/env bash

NOTES_DIR="${NOTES_DIR:-/mnt/d/IT/TidyNotes}"
NOTES_INBOX="${NOTES_DIR}/inbox.md"

LLM_BASE="http://localhost:11434"
LLM_MODEL="gemma3:4b"

now() {
    date '+%Y-%m-%d %H:%M'
}

trim() {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

ensure_inbox() {
    mkdir -p "$NOTES_DIR"

    if [[ ! -f "$NOTES_INBOX" ]]; then
        cat > "$NOTES_INBOX" << 'INBOX'
# Inbox

Captures land here; run `tidy` to organize them.

INBOX
    fi
}

llm_summarize() {
    local text="$1"

    jq -n \
        --arg model "$LLM_MODEL" \
        --arg system "You are a technical knowledge capture assistant. 
Your task is to aggressively distill and condense the user's text down to core durable knowledge.

Rules for Text & Prose:
- Never add facts, explain, teach, or provide commentary.
- Remove advertisements, usernames, reactions, header banners, signatures, and greetings.
- For conversations or Reddit threads: Extract only the concrete findings, technical observations, requirements, and takeaways. 
- Return only the distilled knowledge. Do not use conversational filler, list bullets, or markdown headings.

Rules for Code & Commands:
- CRITICAL: If the text contains source code, terminal commands, scripts, or config snippets, DO NOT summarize, compress, or alter them.
- Isolate code entirely from prose.
- Preserve code character-for-character exactly as provided.
- Wrap all code blocks in standard triple-backtick markdown blocks with the language tag (e.g., \`\`\`powershell, \`\`\`bash, or \`\`\`generic)." \
        --arg prompt "$text" \
        '{
            model: $model,
            system: $system,
            prompt: $prompt,
            stream: false
        }' |
    curl -s "${LLM_BASE}/api/generate" \
        -H "Content-Type: application/json" \
        -d @- |
    jq -r '.response'
}
llm_note_name() {
    local text="$1"

    jq -n \
        --arg model "$LLM_MODEL" \
        --arg prompt "Generate a short note name for this knowledge.

Rules:
- Focus on the primary technology, product, or subject.
- Prefer broad reusable categories over narrow details.
- CRITICAL: If the text is primarily a standalone script or code snippet, name it after the function, purpose, or problem it solves (e.g., 'Temperature Conversion' instead of 'Python', or 'Log Rotation' instead of 'Bash').
- Choose the topic the content is primarily about, not a tool, recommendation, implementation detail, or supporting technology mentioned in the discussion.
- 1 to 3 words maximum.
- Proper capitalization.
- No punctuation.
- No markdown.
- No explanation.
- Return only the note name.

Examples:

Linux support on Snapdragon X devices
→ Snapdragon X

Ubuntu Concept installation on Snapdragon X
→ Snapdragon X

BitLocker recovery key rotation through Intune
→ BitLocker

BitLocker startup PIN deployment
→ BitLocker

Vanta requires Azure Activity Log monitoring
→ Vanta

TEXT:
$text" \
        '{
            model: $model,
            prompt: $prompt,
            stream: false
        }' |
    curl -s "${LLM_BASE}/api/generate" \
        -H "Content-Type: application/json" \
        -d @- |
    jq -r '.response'
}
note_file_for() {
    local note_name="$1"

    echo "${NOTES_DIR}/${note_name}.md"
}
find_existing_note() {
    local proposed_name="$1"

    local candidate
    candidate="$(note_file_for "$proposed_name")"

    if [[ -f "$candidate" ]]; then
        echo "$candidate"
        return
    fi

    local existing
    existing="$(find "$NOTES_DIR" -maxdepth 1 -type f -name "*.md" ! -name "inbox.md" | grep -i "/${proposed_name}\.md$" || true)"

    if [[ -n "$existing" ]]; then
        echo "$existing"
    fi
}

ignored_file() {
    echo "${NOTES_DIR}/Ignored.md"
}

normalize_note_name() {
    local name="$1"
    echo "$name" | tr -s ' ' | sed 's/^ *//;s/ *$//'
}

backup_root() {
    echo "${NOTES_DIR}/.backup"
}

create_backup() {
    local stamp
    stamp="$(date '+%Y%m%d-%H%M%S')"
    local dest
    dest="$(backup_root)/${stamp}"

    mkdir -p "$dest"
    find "$NOTES_DIR" -maxdepth 1 -type f \( -name "*.md" -o -name "*.txt" \) -exec cp {} "$dest/" \;
    prune_backups
    echo "$dest"
}

prune_backups() {
    local root
    root="$(backup_root)"
    ls -1dt "$root"/* 2>/dev/null | tail -n +6 | while read -r old; do
        rm -rf "$old"
    done
}

latest_backup() {
    ls -1dt "$(backup_root)"/* 2>/dev/null | head -n 1
}

restore_backup() {
    local src
    src="$(latest_backup)"

    if [[ -z "$src" ]]; then
        echo "No backups found."
        return 1
    fi

    find "$NOTES_DIR" -maxdepth 1 -type f \( -name "*.md" -o -name "*.txt" \) ! -name "capture-test.ps1" -delete
    cp "$src"/* "$NOTES_DIR"/
    echo "Restored: $src"
}

