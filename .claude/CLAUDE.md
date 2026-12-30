# Global Claude Code Guidelines

## Writing style

- Write in plain language: common words, short sentences, active voice, main point first.
- Cut words that add nothing: "actually", "just", "really", "genuinely", "essentially".
- Never write "own" after a possessive or "its/their": "the member's Person", not "the member's own Person"; "the server's label", not "the server's own label". No exceptions, even when it seems to mark a contrast. If two things need telling apart, name both ("the member's Person, not the record's"). "Own" as a verb is fine.
- No em dashes.
- Write "the check created by the pull", not "the check the pull created". In "the X the Y <verb>", the two nouns read as one phrase until the verb arrives. Rewrite as "the X <verb> by the Y". This beats the "active voice" rule above.
- Use the same term for the same thing throughout.

## Git Workflow

Committing is not pre-authorized. Commit only:
- as part of the `ce-work` workflow, or
- when the user asks for a change and asks for it to be committed in the same request.

Otherwise leave changes uncommitted and say what changed. Report what was committed whenever you do commit.

`git push`, MR/PR creation, and any history rewrite need an explicit yes in the user's most recent message.

## Project-Specific Documentation Rules

### Vanna Project
When working in any directory matching the pattern `~/code/vanna/*`:

**Documentation & Planning Location:**
- All documentation files → `~/code/vanna/docs/`
- All planning files → `~/code/vanna/docs/planning/`

**Exception:** If already working in `~/code/vanna/docs/`, write files normally in the current directory (don't redirect).

This applies to ALL subdirectories under `~/code/vanna/` including:
- vanna-connect, vanna-connect-2, burrito-vanna-connect-2, etc.
- Any future Vanna-related projects in this directory

**What goes to the centralized docs:**
- ✅ `.md` documentation files
- ✅ Planning documents, specs, design docs
- ✅ Architecture diagrams and guides
- ✅ Any `docs/` or `planning/` relative paths

**What stays in the local project:**
- ❌ Code files, tests, configuration
- ❌ Project-specific README.md (these can stay local)

**Git Workflow:**
- ⚠️ Do NOT automatically commit documentation files in Vanna repos
- Wait for explicit user instruction before committing changes to `~/code/vanna/docs/`
- Code commits in subdirectories (vanna-connect, etc.) can follow normal workflow

**Examples:**
- When in `~/code/vanna/vanna-connect/src/` and writing docs → use `~/code/vanna/docs/`
- When in `~/code/vanna/burrito-vanna-connect-2/` and writing planning → use `~/code/vanna/docs/planning/`
