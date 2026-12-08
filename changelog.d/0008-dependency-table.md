[Features]
- `make changelog-deps`, and the release notes `make release` writes,
  list dependency updates as a table: artifact, old version, new
  version and notes, with one row per version when a bump covers
  several (postgresql 16 and 18). Old versions come from the bump's
  `from`, the earlier release notes, or the bump commits before the
  release.
