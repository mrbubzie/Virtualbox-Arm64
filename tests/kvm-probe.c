#include <linux/kvm.h>
#include <sys/ioctl.h>
#include <fcntl.h>
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>

int main(void)
{
    int kvm;
    int vm;
    int vcpu;
    int version;

    struct kvm_vcpu_init init = {0};

    printf("Host page size: %ld bytes\n",
           sysconf(_SC_PAGESIZE));

    kvm = open("/dev/kvm", O_RDWR | O_CLOEXEC);

    if (kvm < 0) {
        perror("open /dev/kvm");
        return 1;
    }

    version = ioctl(kvm, KVM_GET_API_VERSION, 0);

    printf("KVM API version: %d\n", version);

    if (version != KVM_API_VERSION) {
        close(kvm);
        return 2;
    }

    vm = ioctl(kvm, KVM_CREATE_VM, 0UL);

    if (vm < 0) {
        perror("KVM_CREATE_VM");
        close(kvm);
        return 3;
    }

    if (ioctl(vm, KVM_ARM_PREFERRED_TARGET, &init) < 0) {
        perror("KVM_ARM_PREFERRED_TARGET");
        close(vm);
        close(kvm);
        return 4;
    }

    vcpu = ioctl(vm, KVM_CREATE_VCPU, 0UL);

    if (vcpu < 0) {
        perror("KVM_CREATE_VCPU");
        close(vm);
        close(kvm);
        return 5;
    }

    if (ioctl(vcpu, KVM_ARM_VCPU_INIT, &init) < 0) {
        perror("KVM_ARM_VCPU_INIT");
        close(vcpu);
        close(vm);
        close(kvm);
        return 6;
    }

    printf("ARM64 KVM vCPU initialized successfully.\n");

    close(vcpu);
    close(vm);
    close(kvm);

    return 0;
}