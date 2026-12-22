# Contributing to dart_duckdb2

[Back to dart_duckdb2](../README.md)

Target the [main branch](https://github.com/richyo-codes/duckdb-dart/tree/main)
for changes to this distribution. Include a minimal reproduction or a
regression test, the target platform, and the Dart and DuckDB versions.
Reserve upstream reports for issues reproduced against the upstream package.

New public APIs added for DuckDB 2.0 must be labeled **Experimental** in their
Dart documentation and release notes until explicitly stabilized. Include tests
for successful operations, null and empty inputs, errors, resource cleanup, and
platform limitations alongside each API. Experimental APIs may change between
releases; exposing a feature does not imply native/Web parity.

## API documentation

Start with the [public Dart library](../lib/dart_duckdb2.dart) and the
[API declarations](../lib/src/api/). Run `dart doc` from this checkout to
generate documentation for the fork.

## DuckDB 2.0 compatibility

The Dart interface uses the legacy C API that DuckDB 2.0 continues to export.
This does not expose all new 2.0 types or the separate `duckdb_v2.h` API.

```sh
DUCKDB_TEST_VERSION=v2.0.1 dart test test/ffi test/types test/api test/hooks
```

## Releasing the native binaries and Dart package

1. Review the engine commit, native tag and repository in `src/native_config.json`.
   A manual **Native binary release** run produces test artifacts only. Test
   these on devices before tagging. The workflow checks Android architecture
   and 16 KB alignment, iOS architecture and SDK, and packages license notices.
   The Dart hook extracts each archive twice, including once offline. Both
   copies must match the compiled library byte for byte.
2. Push the exact configured tag (initially `native-v2.0.1-r1`) to build and
   **publish a public GitHub release** after all five targets pass. Each archive
   has a SHA-256 sidecar and provenance JSON. The workflow refuses to overwrite
   a release. Increment the revision for rebuilds. After publication, CI
   downloads all five targets anonymously, compares their checksums with the
   original CI builds, then uploads a `native-pins-<tag>`
   artifact containing the proposed `src/native_config.json`. If this step
   fails, check the public release before continuing to package publication.
3. Run `python3 tools/pin_native.py` to download and verify all five archives
   anonymously. Review and commit the resulting SHA-256 pins. Run
   `python3 tools/pin_native.py --check` and `dart pub publish --dry-run`.
4. Publish the first package version manually with `dart pub publish`.
   For subsequent releases, configure [pub.dev automated publishing](https://dart.dev/tools/pub/automated-publishing)
   for this repository, tag pattern `dart-v{{version}}` and the protected
   GitHub environment `pub.dev`. Protect both release tag patterns.
   Pushing `dart-v<pubspec version>` checks the tag, public archives and pins,
   runs the dry run and CI suite, then publishes with OIDC.
5. The workflow compares the hosted archive to the tagged commit and creates
   a GitHub Release from the matching changelog section. A rerun skips the
   pub.dev upload if the exact version already exists. A mismatch stops the run.

For a manual pub.dev publication that predates the tag workflow, update
`.github/dart-release.json` on `main` with the full publication commit and
the SHA-256 digest of the hosted archive. This path verifies the published
files and creates the missing tag and GitHub Release without uploading to
pub.dev. Use it only for the current stable release, which becomes Latest.
