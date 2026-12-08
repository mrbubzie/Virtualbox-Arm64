# VirtualBox Linux ARM64 — experimental port bootstrap

This is a diagnostic source-build kit, NOT a working VirtualBox port or installable package. It uses the upstream 7.2.22 source release as a starting point, with native ARM64 Arch Linux userspace on GitHub Actions. No hypervisor integration patches are included yet. The upstream configure or compilation may fail; that is the intended first diagnostic milestone.

Upload the contents to a GitHub repository, then run Experimental ARM64 source build from Actions. Download arm64-port-diagnostics even on failure. The workflow uses a third-party Arch Linux ARM container and upstream checksum manifest (not independently authenticated). Dependency names and build flags have not been verified on a live ARM runner.

The standalone KVM probe checks ARM vCPU initialization, not guest execution or VirtualBox integration. On an ARM Linux host with KVM access, compile with `cc -Wall -Wextra tests/kvm-probe.c -o kvm-probe` and run `./kvm-probe`. It does not modify the host kernel. Test on both 4K and 16K page hosts. Hosted CI may not expose KVM.

Remaining milestones: native build fixes; Linux ARM NEM backend with KVM memory slots, register synchronization, GIC, timer and exit handling; firmware and device integration; guest boot; Arch package and runtime tests. Do not install experimental binaries over an existing VirtualBox installation.
