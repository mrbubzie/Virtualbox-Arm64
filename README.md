# VirtualBox ARM64 full-build kit (experimental)
Upload all files including .github, then run Actions > VirtualBox ARM64 full build. Blank upstream_ref uses the pinned source revision; specify a commit for reproducibility. Native ARM64 only. No manual source download or Cyberus patches. The workflow requests upstream driverless NEM and attempts full compilation and development packaging. It does not implement missing ARM64 KVM code. Configure options and dependencies are unverified against upstream. Hardening is disabled; do not use for production or untrusted guests. Package layout and dependencies are provisional. A successful CLI check does not establish guest boot capability. Hosted runners may not expose KVM; test on actual Asahi hardware, including 16K pages. No package is emitted if compilation or basic CLI checks fail. Logs are uploaded on failure where the runner remains available. The 335-minute build step reserves time for artifact upload within the six-hour job. Local patches are applied in filename order. No source-level ARM64 patches are supplied in this revision.

## V4
Restores container pacman sandbox workaround, adds dependencies from successful CI log, selects configure.py when present, and attempts native kBuild bootstrap with explicit path. Bootstrap and full build are unverified. No new ARM KVM backend implementation is included.

## V5
Builds native kBuild bootstrap with GCC GNU C17 mode to avoid C23 empty-parameter-list incompatibilities observed in glob/fnmatch.c. Flags are scoped to bootstrap. Full compilation and runtime remain unverified.

V7: explicit KBUILD_BIN_PATH, configure path retries, and detection diagnostics. Ubuntu kBuild compatibility remains unverified.

V8: locate the actual kBuild makefile root and validate kmk and kmk_ash before Oracle configure. Native compilation and KVM runtime remain unverified.

V9: Enable upstream Linux local IPC internal networking transport; require VBoxIntNetSwitch in package. Runtime remains untested.

## V10
Resolve Qt6 host tools from Arch libexec or versioned binaries inside the disposable build container; verify rcc, moc and uic before compilation. Full build and runtime remain untested.

## V11
Resolve Qt6 host tools directly under /usr/lib/qt6, as confirmed by the V10 CI package listing. Native build and runtime remain unverified.

## V13
Pin the previously used source revision by default; explicit overrides remain possible. Record compiler, OpenSSL and submodule versions; expose KVM only when available; report KVM probe status separately. Audit dynamic linkage across staged binaries, add a desktop launcher, align SDL dependency with build package, and report a missing network switch instead of silently claiming networking works. Preserve the known configure and kBuild setup. GCC/OpenSSL and mixed kBuild compatibility are not resolved by diagnostics alone. Hardening remains disabled for this experimental driverless build. No actual ARM KVM backend patch or guest boot verification is included.

### V13
Use the correct lrelease -version flag. Version and toolchain inventory diagnostics are nonfatal; required executable checks remain mandatory. Full build and runtime remain unverified.

## V14
Disable host module test rule via kBuild command-line override; clear VBoxDrv and ring-0 module flags. Add DocBook XML/XSL packages and check local XML catalog. This is an experimental user-space build, not a verified ARM KVM port.

## V15
Experimental per-source GCC warning demotion for stringop-overflow and maybe-uninitialized in VBoxVMM. These diagnostics remain visible; runtime safety and compiler-wrapper invocation are not verified.

## V16
Extend the GCC compatibility wrapper to ConsoleImpl.cpp only for maybe-uninitialized. The V15 log reports uLUN at lines 4943 and 5062. This is a build workaround, not a verified storage/encryption correctness fix.
