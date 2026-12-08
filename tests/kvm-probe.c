#include <linux/kvm.h>
#include <sys/ioctl.h>
#include <fcntl.h>
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
int main(void) {
 int k = open("/dev/kvm", O_RDWR | O_CLOEXEC);
 if(k<0){perror("open /dev/kvm");return 1;}
 if(ioctl(k,KVM_GET_API_VERSION,0)!=KVM_API_VERSION)return 2;
 int vm=ioctl(k,KVM_CREATE_VM,0UL); if(vm<0){perror("create VM");return 3;}
 struct kvm_vcpu_init init={0};
 if(ioctl(vm,KVM_ARM_PREFERRED_TARGET,&init)<0){perror("preferred target");return 4;}
 int cpu=ioctl(vm,KVM_CREATE_VCPU,0UL); if(cpu<0){perror("create vCPU");return 5;}
 if(ioctl(cpu,KVM_ARM_VCPU_INIT,&init)<0){perror("initialize vCPU");return 6;}
 printf("ARM KVM vCPU initialized; host page size %ld\n",sysconf(_SC_PAGESIZE));
 close(cpu);close(vm);close(k);return 0;
}
