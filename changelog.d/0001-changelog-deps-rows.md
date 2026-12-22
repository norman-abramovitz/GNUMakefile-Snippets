[BugFixes]
- `make changelog-deps` no longer misses or repeats updates (#23). Bumps
  made before a prerelease tag are included. A dependency gets one row even
  when its commit subjects end in different PR numbers or group names. A
  grouped Dependabot commit gets a row per update with its versions, read
  from the commit body.
- `make changelog-deps` fails and prints the current table when the
  dependency fragment already exists, instead of adding a second one.
