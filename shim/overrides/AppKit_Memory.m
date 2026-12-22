// Only this development process is sampled. No account, screen, or input data.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import <mach/mach.h>
#import <os/proc.h>
#import <stdio.h>
#import <malloc/malloc.h>
static dispatch_source_t sampleTimer;
static const uint64_t MiB=1048576;
static void reportMemory(void) {
    task_vm_info_data_t info={0};
    mach_msg_type_number_t count=TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(),TASK_VM_INFO,(task_info_t)&info,&count)!=KERN_SUCCESS) return;
    uint64_t avail=os_proc_available_memory();
    id<MTLDevice> gpu=MTLCreateSystemDefaultDevice();
    fprintf(stderr,"SHIM memory MiB used=%llu free=%llu metal=%llu\n",
        (uint64_t)info.phys_footprint/MiB,avail/MiB,(uint64_t)gpu.currentAllocatedSize/MiB);
    if (avail && avail<640*MiB) malloc_zone_pressure_relief(NULL,0);
}
__attribute__((constructor)) static void setupMemoryObserver(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if(sampleTimer) return;
        sampleTimer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_global_queue(QOS_CLASS_UTILITY,0));
        dispatch_source_set_timer(sampleTimer,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),NSEC_PER_SEC,NSEC_PER_SEC/10);
        dispatch_source_set_event_handler(sampleTimer,^{ @autoreleasepool { reportMemory(); } });
        dispatch_resume(sampleTimer);
    });
}
