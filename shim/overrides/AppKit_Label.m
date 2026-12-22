// The UIKit re-export of NSFont lacks the desktop label convenience method.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <stdio.h>
static id LabLabelFont(id cls, SEL sel, CGFloat size) {
    return [UIFont systemFontOfSize:size > 0 ? size : UIFont.labelFontSize];
}
__attribute__((constructor)) static void InstallLabelFont(void) {
    Class font = NSClassFromString(@"NSFont");
    if (font && class_addMethod(object_getClass(font), NSSelectorFromString(@"labelFontOfSize:"),
                                (IMP)LabLabelFont, "@@:d")) fprintf(stderr,"LAB label font available\n");
}
