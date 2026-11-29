# Plan writers

One writer drafting a multi-item plan reads the whole codebase into one context (317k
tokens, measured); one writer per item costs 52–91k each.

1. Settle every design decision in the main session first: precedent, names, what is kept.
2. Dispatch one judgement helper per item. Each writes its task to `/tmp/<plan>-parts/`.
   Each brief carries a skeleton (Goal, Facts, Decisions), one shared rules file, a read
   cap (±25 lines around a cited line), a tool-call cap (about 35), and one short finished
   task as the format model. Tell it to write a "re-check at HEAD" step for the executor
   rather than research further.
3. Splice the parts into the plan file yourself: the main session is its only editor.
4. Check the spliced plan against its own executor rules; drafts break them (two used
   `git add -A` under a plan that banned it).
5. A design gap a writer reports goes back to that writer as a follow-up.
6. For a code-heavy plan, send one read-only judgement reviewer per plan half, with the
   part files and a checklist: compiles? behaviour unchanged? cross-task names agree?
   citations hold? rules kept? Do this before the plan is committed; it catches compile
   blockers the writers miss.
