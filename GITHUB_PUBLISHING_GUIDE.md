# Publishing this repository on GitHub

## Before first push

1. Review the source tree and ensure that no private media, signing keys, registry credentials, local SDK paths or machine-specific configuration is included.
2. Resolve dependencies with the supported Flutter SDK and commit the resulting `pubspec.lock`.
3. Run the commands in `CONTRIBUTING.md` and review `VALIDATION_REPORT.md`.
4. Keep the GitHub Actions `contents` permission read-only for validation. Release publishing needs write permission only in the tag-triggered release job.

## Create a repository and push

```bash
git init
git add .
git status --short
git diff --cached --stat
git commit -m "Initial public release: AmitarGalleryPlayer 1.0.0"
git branch -M main
git remote add origin https://github.com/<owner>/<repository>.git
git push -u origin main
```

Replace `<owner>` and `<repository>` with the destination you control. Inspect the staged file list before commit; do not use `git add -f` for ignored local settings or credentials.

## Pull requests and updates

Use a feature branch and a pull request. Let GitHub Actions validate the pull request before merging. The workflow checks out the triggering commit and does not auto-commit, force-push or rewrite the source branch.

## Releases

The tag-triggered workflow builds platform artifacts and publishes a GitHub Release with SHA-256 manifests. Create a version tag only after every required platform job is successful. Store signing keys and credentials in protected GitHub Actions secrets; never put them in repository files.

## Repository secrets for Android signing

Android signing is optional for QA. To sign publisher outputs, configure all four secrets together:

- `AMITAR_ANDROID_KEYSTORE_BASE64`
- `AMITAR_ANDROID_STORE_PASSWORD`
- `AMITAR_ANDROID_KEY_PASSWORD`
- `AMITAR_ANDROID_KEY_ALIAS`

The workflow rejects a partial set. If none are configured, QA output uses a non-publisher key. Apple signing is separate and requires publisher-managed Apple certificates and provisioning profiles.
