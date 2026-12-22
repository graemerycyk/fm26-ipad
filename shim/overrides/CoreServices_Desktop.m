#include <stdint.h>
#include <stdio.h>
// These legacy macOS filesystem calls have no FSRef equivalent on iPad.
// Report unimpErr and never supply a successful result with a null object.
int32_t FSPathMakeRef(const uint8_t *path, void *ref, uint8_t *dir) {
    fprintf(stderr, "LAB FSPathMakeRef unavailable\n");
    return -4;
}
int32_t LSCopyKindStringForRef(const void *ref, void **kind) {
    if (kind) *kind = NULL;
    fprintf(stderr, "LAB LSCopyKindStringForRef unavailable\n");
    return -4;
}
// No macOS Apple event routing, catalog or Launch Services database.
#define NO_DESKTOP_API(name) int32_t name(void) { fprintf(stderr,"LAB unavailable: " #name "\n"); return -4; }
NO_DESKTOP_API(AEBuildAppleEvent)
NO_DESKTOP_API(AESendMessage)
NO_DESKTOP_API(FSGetCatalogInfo)
NO_DESKTOP_API(FSGetVolumeInfo)
NO_DESKTOP_API(LSRegisterURL)
void *FSCreateStringFromHFSUniStr(void) { return NULL; }
NO_DESKTOP_API(FSRefMakePath)
NO_DESKTOP_API(LSSharedFileListItemRemove)
NO_DESKTOP_API(LSSharedFileListItemResolve)
NO_DESKTOP_API(LSOpenCFURLRef)
void *LSSharedFileListCreate(void) { return NULL; }
void *LSSharedFileListCopySnapshot(void) { return NULL; }
void *LSSharedFileListInsertItemFSRef(void) { return NULL; }
void *LSSharedFileListItemCopyDisplayName(void) { return NULL; }
const void *kLSSharedFileListItemBeforeFirst = NULL;
const void *kLSSharedFileListSessionLoginItems = NULL;
