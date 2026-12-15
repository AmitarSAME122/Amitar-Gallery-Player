# Package mirrors by ecosystem

## There is no universal public mirror URL

Package managers use different protocols, metadata layouts and authentication models. A single public hostname cannot be assumed to serve Flutter/Pub, npm, PyPI, Maven/Gradle, Go modules, Cargo, NuGet and OS packages through one interchangeable URL.

For a managed, multi-ecosystem mirror/cache, use a repository manager and create a **remote repository per upstream package type**, then aggregate local and remote repositories through the corresponding **virtual repository**. JFrog Artifactory documents support for Pub/Dart, npm, PyPI, Maven, Gradle, Go Modules, Cargo, NuGet and other formats; its virtual repositories provide a single endpoint *per package type*, not one endpoint shared by every client. <https://docs.jfrog.com/artifactory/docs/supported-package-types> · <https://docs.jfrog.com/artifactory/docs/pub-repositories> · <https://docs.jfrog.com/artifactory/docs/virtual-repositories>

Nexus Repository also documents proxy/hosted/group support for Pub/Flutter packages. <https://help.sonatype.com/en/pub-repositories.html>

## Flutter and Dart (TUNA primary)

The Flutter documentation currently lists TUNA as a community-run Flutter SDK/artifact and Pub mirror. On Windows PowerShell, set these values **for the current terminal only**:

```powershell
$env:PUB_HOSTED_URL = 'https://mirrors.tuna.tsinghua.edu.cn/dart-pub'
$env:FLUTTER_STORAGE_BASE_URL = 'https://mirrors.tuna.tsinghua.edu.cn/flutter'
```

`FLUTTER_STORAGE_BASE_URL` is the value for Flutter SDK and engine/artifact downloads. `PUB_HOSTED_URL` is the Dart Pub package registry. They are different endpoints and both may be required when Flutter needs to download artifacts and packages.

Alternative community mirror (CFUG), also listed by Flutter:

```powershell
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
```

For Command Prompt, current-session equivalents:

```bat
set "PUB_HOSTED_URL=https://mirrors.tuna.tsinghua.edu.cn/dart-pub"
set "FLUTTER_STORAGE_BASE_URL=https://mirrors.tuna.tsinghua.edu.cn/flutter"
```

Unset the PowerShell variables to return to Pub/Flutter defaults in that shell:

```powershell
Remove-Item Env:PUB_HOSTED_URL -ErrorAction SilentlyContinue
Remove-Item Env:FLUTTER_STORAGE_BASE_URL -ErrorAction SilentlyContinue
```

These settings are not embedded in the project and this repository does not alter the developer's global environment. Flutter cautions that community mirrors are operated independently and their long-term availability is not guaranteed by the Flutter team. <https://docs.flutter.dev/community/china>

## Other package ecosystems

The following are examples of ecosystem-specific endpoints. Check the operator's current status and TLS certificate from your region before adopting them.

| Ecosystem | Example endpoint / configuration | Scope |
|---|---|---|
| Python / PyPI | `https://mirrors.tuna.tsinghua.edu.cn/pypi/web/simple` | Python package index; configure pip/uv per tool |
| Go modules | `GOPROXY=https://goproxy.cn,direct` | Go module proxy; checksum verification remains a separate Go mechanism |
| Rust / Cargo | `sparse+https://rsproxy.cn/index/` | Cargo sparse index; crate downloads use the service's matching config |
| Rust toolchain | `RUSTUP_DIST_SERVER=https://rsproxy.cn` and `RUSTUP_UPDATE_ROOT=https://rsproxy.cn/rustup` | rustup distributions and update metadata; not Cargo's index setting |
| Maven Central | `https://maven.aliyun.com/repository/public` | Maven Central artifacts; configure in Maven/Gradle repository declarations |
| Android Google Maven | `https://maven.aliyun.com/repository/google` | Google Android artifacts; keep `google()` as a trusted fallback where appropriate |
| npm | `https://registry.npmjs.org` (official) | npm registry; use an npm-compatible proxy/cache such as the npm remote repository type in your repository manager for a private cache |
| NuGet | NuGet.org official source or a NuGet-compatible remote/virtual repository | .NET packages; configure NuGet source mapping and credentials explicitly |

Do not set a Maven Central mirror as a replacement for Google's Android Maven or the Gradle Plugin Portal. Plugin resolution, Android artifacts and Maven Central dependencies are distinct repository scopes. Preserve canonical repositories as fallbacks when possible.

## Recommended setup

- **For an individual developer:** prefer official registries when reachable. Use the Flutter/TUNA values above only when Flutter downloads fail due to regional connectivity; try CFUG if TUNA is unavailable.
- **For a team:** configure Artifactory or Nexus with separate remote/virtual repositories and a cache policy per format. Add authentication, TLS, retention and upstream health monitoring. Use the same package-manager configuration in local environments and CI.
- **For public GitHub source:** do not commit mirror environment variables, private registry credentials, per-user `.npmrc`, Maven settings with tokens, or absolute SDK paths. Use CI secrets for authenticated sources.

Mirror configuration improves reachability; it does not repair DNS, a blocked proxy, invalid system time, TLS inspection, incorrect credentials or a dependency whose upstream has been removed. Keep integrity verification and lockfiles enabled.
