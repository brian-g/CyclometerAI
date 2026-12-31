---
name: systematic-debugging
description: Use when encountering any bug, test failure, or unexpected behavior, before proposing fixes
---

# Systematic Debugging

Find the root cause before proposing a fix; a fix aimed at the symptom doesn't hold. This applies to bugs that look simple too, and matters most under time pressure or once a first fix hasn't worked.

## Finding the cause

- Reproduce the problem first. If you can't, gather more data instead of guessing.
- When the failure crosses components (CI → build → signing, client → reducer → persistence), log what enters and leaves each boundary and run once, so the evidence shows which layer fails before you investigate that layer.
- When the bad value surfaces deep in a call stack, trace it back to where it originates and fix it there (`root-cause-tracing.md`).
- Compare against similar code in this repo that works, and read a reference pattern in full before adapting it.
- State one hypothesis ("X is the cause because Y") and test it with the smallest change. If it's wrong, undo that change before trying the next. If you don't understand something, say so.

## Fixing it

- Write a failing test or minimal reproduction before the fix.
- Fix the cause with one change, without bundled refactoring.
- Run the tests and show their output before claiming success.
- After three failed fixes, stop. Repeated failures that each surface somewhere new usually mean the design is wrong, so discuss the architecture with the user before a fourth attempt.

If the cause turns out to be environmental, timing-dependent or external, say what you investigated and handle it explicitly (a retry, timeout or error message).

## Supporting techniques

In this directory:

- `root-cause-tracing.md`: trace a bug backward through the call stack to its trigger
- `defense-in-depth.md`: add validation at multiple layers after finding the root cause
- `condition-based-waiting.md`: replace arbitrary timeouts with condition polling
