# Healthy AI Coding Workflow Guide (Graphify + Gemini-Kit)

This document is a **complete, self-contained blueprint** of our healthy AI coding workflow—from initial setup to the enhanced **Planner → Critic → Execute** system. Even if a fresh machine or agent has **no pre-installed skills**, following this guide reproduces the exact setup.

---

## 1. Core Philosophy

1. **Navigate by Knowledge Graph First (`graphify`)**
   - Build a persistent knowledge graph (`graphify-out/`) for every repository so the agent reads `GRAPH_REPORT.md` and runs `graphify query` / `graphify path` / `graphify explain` instead of wasting tokens grepping raw files.
   - Keep the graph fresh after code edits with `graphify update .` (AST-only, zero LLM cost).
2. **Triage Every Request (`gemini-kit-workflow`)**
   - **Quick Tasks** (explicit `"quick"`, simple Q&A, single-line typo/lookup) → **Common Quick Path** (direct execution + targeted check, minimal overhead).
   - **Standard / Complex Tasks** (features, refactors, multi-file edits, debugging, architecture, hooks/tooling) → **Planner → Critic → Execute & Verify**.

---

## 2. The Enhanced 3-Phase Loop

### Phase 1 — Planner (Strict No-Code-Write Rule)
- **Absolute Ban on Code Edits During Planning:** Read context first (preferring `graphify-out/GRAPH_REPORT.md` and `graphify query`), then draft the plan.
- **Scenario-Based Skill Routing:** Select only the skills needed for best code quality:
  - Codebase / architecture exploration → `graphify`
  - Minimal, bloat-free diffs (YAGNI) → `ponytail`
  - Frontend / UI / UX → `impeccable`, `unslop`, `web-design-guidelines`
  - Debugging / testing / security / code review → `debug`, `testing`, `security`, `code-review`
- **Task Contract (`INPUT → OUTPUT → VERIFY`):** Every step must state what it reads, what it produces, how it will be verified, and a rollback strategy.

### Phase 2 — Critic (4-Point Gate + Independent Subagent)
Before writing code or making destructive changes, stress-test the plan on 4 axes:
1. **Prior Solutions:** Are we reusing existing helpers/repositories/patterns instead of reinventing them?
2. **Edge Cases & Platform Quirks:** Boundary conditions, failure modes, Windows/PowerShell escaping, missing tools.
3. **2nd-Order Effects:** Could this break sibling modules, sync loops, hooks, or global configs?
4. **Simplicity (YAGNI):** Can any step or abstraction be removed or merged?

> **High-Risk Rule:** For large refactors, security/auth changes, or >3-file edits, spawn an **independent read-only `research` subagent** as the Critic so the same context that wrote the plan isn't grading its own homework. Fix all Critical/Warning issues before executing.

### Phase 3 — Execute & Verify
- Execute the reviewed plan step-by-step.
- Run relevant tests, linters, or simulated checks **after the final edit** (never claim a pass without observing it, and explicitly report any tools/SDKs missing from the environment).
- Run `graphify update .` if `graphify-out/` exists and code changed.

---

## 3. Reproducing the Setup From Scratch (Zero Skills Required)

### Step A — Install Graphify
```bash
pip install graphifyy
cd /path/to/your/repo
graphify antigravity install
```
Then build the graph (`/graphify .` in your agent, or `graphify extract .` for headless AST+LLM).

### Step B — Global Antigravity `hooks.json`
Place this at `~/.gemini/config/hooks.json` (`C:\Users\<USER>\.gemini\config\hooks.json` on Windows):

```json
{
  "graphify-context": {
    "PreInvocation": [
      {
        "type": "command",
        "command": "python hooks\\graphify_hook.py",
        "timeout": 5
      }
    ]
  },
  "gemini-kit-workflow": {
    "PreInvocation": [
      {
        "type": "command",
        "command": "python hooks\\gemini_kit_hook.py",
        "timeout": 5
      }
    ]
  }
}
```

### Step C — Hook Script 1: `~/.gemini/config/hooks/graphify_hook.py`
```python
import json
import sys
from pathlib import Path


def _find_graphify_root(payload: dict) -> Path | None:
    candidates: list[str] = []
    cwd = payload.get("cwd")
    if isinstance(cwd, str) and cwd:
        candidates.append(cwd)
    for wp in payload.get("workspacePaths") or []:
        if isinstance(wp, str) and wp and wp not in candidates:
            candidates.append(wp)

    for raw in candidates:
        root = Path(raw)
        if (root / "graphify-out" / "GRAPH_REPORT.md").is_file() or (root / "graphify-out" / "graph.json").is_file():
            return root
    return None


def main() -> None:
    try:
        payload = json.loads(sys.stdin.read() or "{}")
    except Exception:
        print("{}")
        return

    if payload.get("invocationNum", 0) != 0:
        print("{}")
        return

    root = _find_graphify_root(payload)
    if root is None:
        print("{}")
        return

    msg = (
        f"graphify: Knowledge graph detected at {root / 'graphify-out'}. "
        "Before answering codebase/architecture questions or grepping raw files, "
        "read graphify-out/GRAPH_REPORT.md and use `graphify query`, `graphify path`, "
        "or `graphify explain` (or graphify MCP tools if active). "
        "After modifying code files, run `graphify update .` to keep the graph current."
    )
    print(json.dumps({"injectSteps": [{"systemMessage": {"systemMessage": msg}}]}))


if __name__ == "__main__":
    main()
```

### Step D — Hook Script 2: `~/.gemini/config/hooks/gemini_kit_hook.py`
```python
import json
import re
import sys

_QUICK_PATTERNS = re.compile(
    r"\b(quick|quickly|briefly|short answer|one-liner|typo|rename|what is|explain|status)\b",
    re.IGNORECASE,
)
_COMPLEX_PATTERNS = re.compile(
    r"\b(build|implement|refactor|architect|design|migrate|debug|fix bug|workflow|hook|pipeline|plan|review|audit|create|integrate|setup|configure)\b",
    re.IGNORECASE,
)


def _is_quick_task(user_input: str) -> bool:
    text = (user_input or "").strip()
    if not text:
        return True
    if re.search(r"\bquick\b", text, re.IGNORECASE):
        return True
    if len(text) < 60 and _QUICK_PATTERNS.search(text) and not _COMPLEX_PATTERNS.search(text):
        return True
    return False


def main() -> None:
    try:
        payload = json.loads(sys.stdin.read() or "{}")
    except Exception:
        print("{}")
        return

    if payload.get("invocationNum", 0) != 0:
        print("{}")
        return

    user_input = payload.get("lastUserInput") or ""
    if _is_quick_task(user_input):
        msg = (
            "gemini-kit-workflow [QUICK PATH]: Treat this as a quick task. "
            "Use the Common Quick Path: act directly with minimal overhead and run a targeted check."
        )
    else:
        msg = (
            "gemini-kit-workflow [PLANNER -> CRITIC -> EXECUTE]: "
            "1) PLANNER (no code writes yet): draft scope, skill-routing (graphify/ponytail/debug/testing/security), INPUT->OUTPUT->VERIFY steps, and rollback. "
            "2) CRITIC: run the 4-point gate (prior solutions, edge cases/platform quirks, 2nd-order effects, YAGNI); use an independent research subagent critic for high-risk or >3-file changes. "
            "3) EXECUTE & VERIFY."
        )

    print(json.dumps({"injectSteps": [{"systemMessage": {"systemMessage": msg}}]}))


if __name__ == "__main__":
    main()
```

### Step E — Workflow Skill: `~/.gemini/config/skills/gemini-kit-workflow/SKILL.md`
Save the Planner → Critic → Execute checklist as a skill with `name: gemini-kit-workflow` so it is progressively disclosed whenever needed.
