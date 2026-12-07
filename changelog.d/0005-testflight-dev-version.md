[BugFixes]
- `make testflight` deployed an older release instead of the one it had
  just built. Every fresh checkout builds the same dev version, and the
  upload renamed it on the director (`--rebase`), so the deploy found the
  first release ever uploaded under that version. Each run now builds a
  version no other upload has (`0+dev.<UTC timestamp>`) and deploys it.
