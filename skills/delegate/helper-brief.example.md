Rules for every helper in this repo. They add to the task that follows.

- **`.env` is never read and never edited.** Ask the caller for a setting you need.
- **Config files change only where the task names the setting.**
- **Formatting:** run the formatter on your own files only.
- **Build and test output goes to a scratch file**; read only the tail or the failures.
- **One full suite pass at most**, then targeted reruns.
- **Live databases are read-only and never copied.** Test a migration against a fresh database.
