[BugFixes]
- `make release` on Linux found no earlier release to bump from: GNU
  `expr` failed the check on every final tag (BSD `expr` passed it), so
  the version started over at 0.1.0 and the tag lost its prefix. The tag
  check no longer uses `expr`, and a version without the tag prefix now
  stops the release instead of publishing it.
- An rc and a final tagged in the same second no longer make the next
  release bump from the rc.
