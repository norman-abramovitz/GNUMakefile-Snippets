[Features]
- `make snippets-merge` adds files upstream added after the newest
  pinned tag, fetched at the merge target and recorded in
  `snippets.sha256`. A file upstream already had at that pin and the
  copy lacks was left out on purpose and stays out. `DRYRUN=yes` lists
  the files it would add. Merging named paths adds nothing.

[BugFixes]
- The test suite passes on Linux and as root.
