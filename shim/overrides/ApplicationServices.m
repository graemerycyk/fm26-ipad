#include <stdint.h>
// No access to a desktop Process Manager.
int16_t GetCurrentProcess(void *psn) { return -4; }
int16_t GetFrontProcess(void *psn) { return -4; }
int16_t GetProcessPID(const void *psn, int32_t *pid) { return -4; }
