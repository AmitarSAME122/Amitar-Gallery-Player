# Security policy

## Supported release

Security fixes are applied to the current maintained release line. For the initial public release, that line is `1.0.x`.

## Reporting a vulnerability

Do not publish secrets, private media, access tokens or exploitable proof-of-concept details in a public issue. Use GitHub's private vulnerability reporting feature if enabled for the repository. Otherwise, contact the project maintainer through a private channel listed in the repository profile.

Include the affected version, operating system, Flutter version, minimum reproduction steps and impact. Redact file paths, usernames, media contents and tokens from logs.

## Security design notes

- Android does not request `MANAGE_EXTERNAL_STORAGE`.
- Mobile media-library access is permission-gated and performed through platform media APIs.
- Desktop recursive scan starts only after explicit user selection of a folder; symbolic links are not followed.
- Browser file access uses browser-provided pickers/handles and downloads; the app cannot bypass browser permissions.
- Build/signing credentials are not included. Keep signing keys, certificates, provisioning files and passwords in local secure storage or GitHub Actions Secrets/Environments.
- Keep Flutter, platform SDKs and dependencies current and review dependency notices before releases.

## Application lock and hidden collections

- The optional application lock supports a 6–12 digit PIN, a password of at least 8 characters, or a 5–9 point pattern. The raw credential is not stored; a salted PBKDF2-HMAC-SHA-256 verifier is stored through `flutter_secure_storage`.
- Failed unlock attempts are rate-limited. A configured lock is applied at application startup; hidden-item access separately requires a vault unlock during the current session.
- Hidden flags restrict visibility and restore actions inside the application. They do **not** encrypt, move, or delete the original media files. Anyone with direct filesystem/account access to those files may still open them outside the app.
- Browser secure storage is experimental and requires a secure context (`https://` or `localhost`); browser credentials are scoped to the site's origin. Do not deploy the Web build over plain HTTP when app-lock storage is enabled.
- Native secure-storage guarantees depend on the operating system's keystore/keychain implementation. On Linux, `flutter_secure_storage` uses libsecret and requires a working Secret Service provider (for example GNOME Keyring or KWallet) and an active D-Bus user session; without it, app-lock storage must fail closed and surface an actionable error. The app does not provide a master-password bypass; users should keep their configured credential safe.
