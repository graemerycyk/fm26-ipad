// Process-local counters for desktop callers of the SysV semaphore ABI.
// No kernel semaphore calls, shared memory, external names or helper processes.
#include <sys/sem.h>
#include <pthread.h>
#include <errno.h>
#include <limits.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

enum { SETS = 64, COUNTERS = 64, OPERATIONS = 128, MAX_VALUE = 32767 };
typedef struct {
    int id; // 0 = unused. Reusing a slot issues a new ID.
    struct semid_ds info;
    struct sem counters[COUNTERS];
} LocalSet;

static LocalSet sets[SETS];
static int lastID;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;

static LocalSet *lookup(int id) {
    if (id > 0)
        for (int i = 0; i < SETS; i++)
            if (sets[i].id == id) return &sets[i];
    return NULL;
}

// Rate-limit even failures, since a nonblocking request may be polled.
static int result(const char *op, int cmd, int value, int error) {
    static atomic_uint successes, failures;
    int saved = errno;
    int ret = error ? -1 : value;
    if (atomic_fetch_add(error ? &failures : &successes, 1) < 16)
        fprintf(stderr, "LAB %s cmd=%d ret=%d errno=%d\n", op, cmd, ret, error);
    errno = error ? error : saved;
    return ret;
}

#define EXPORT __attribute__((visibility("default")))

EXPORT int semget(key_t key, int n, int flags) {
    LocalSet *slot = NULL, *found = NULL;
    int value = 0, err = 0;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < SETS; i++) {
        if (!sets[i].id) slot = &sets[i];
        else if (key != IPC_PRIVATE && sets[i].info.sem_perm._key == key) found = &sets[i];
    }
    if (n < 0 || n > COUNTERS || (flags & ~(IPC_CREAT | IPC_EXCL | 0777))) err = EINVAL;
    else if (found) {
        if ((flags & IPC_CREAT) && (flags & IPC_EXCL)) err = EEXIST;
        else if (n > found->info.sem_nsems) err = EINVAL;
        else if (flags & (SEM_R | SEM_A) & ~found->info.sem_perm.mode) err = EACCES;
        else value = found->id;
    } else if (key != IPC_PRIVATE && !(flags & IPC_CREAT)) err = ENOENT;
    else if (!n) err = EINVAL;
    else if (!slot || lastID == INT_MAX) err = ENOSPC;
    else {
        memset(slot, 0, sizeof *slot);
        value = slot->id = ++lastID;
        slot->info.sem_nsems = (unsigned short)n;
        slot->info.sem_ctime = time(NULL);
        slot->info.sem_perm.mode = flags & 0777;
        slot->info.sem_perm._key = key;
        slot->info.sem_perm.uid = slot->info.sem_perm.cuid = geteuid();
        slot->info.sem_perm.gid = slot->info.sem_perm.cgid = getegid();
    }
    pthread_mutex_unlock(&lock);
    return result("semget", 0, value, err);
}

EXPORT int semctl(int id, int index, int cmd, ...) {
    union semun arg = {0};
    if (cmd == SETVAL || cmd == SETALL || cmd == GETALL || cmd == IPC_STAT) {
        va_list ap;
        va_start(ap, cmd);
        arg = va_arg(ap, union semun);
        va_end(ap);
    }
    int value = 0, err = 0;
    pthread_mutex_lock(&lock);
    LocalSet *s = lookup(id);
    if (!s) err = EINVAL;
    else if (cmd == IPC_RMID) {
        s->id = 0;
        pthread_cond_broadcast(&changed);
    } else if (cmd == IPC_SET) err = ENOTSUP; // No permission changes.
    else if (cmd < IPC_STAT || cmd > SETALL) err = EINVAL;
    else if (!(s->info.sem_perm.mode & ((cmd == SETVAL || cmd == SETALL) ? SEM_A : SEM_R)))
        err = EACCES;
    else if (cmd == IPC_STAT) {
        if (!arg.buf) err = EFAULT;
        else *arg.buf = s->info;
    } else if (cmd == GETALL || cmd == SETALL) {
        if (!arg.array) err = EFAULT;
        else if (cmd == GETALL) {
            for (int i = 0; i < s->info.sem_nsems; i++) arg.array[i] = s->counters[i].semval;
        } else {
            for (int i = 0; i < s->info.sem_nsems; i++)
                if (arg.array[i] > MAX_VALUE) err = ERANGE;
            if (!err) {
                for (int i = 0; i < s->info.sem_nsems; i++) {
                    s->counters[i].semval = arg.array[i];
                    s->counters[i].sempid = getpid();
                }
                s->info.sem_ctime = time(NULL);
                pthread_cond_broadcast(&changed);
            }
        }
    } else if (index < 0 || index >= s->info.sem_nsems) err = EINVAL;
    else {
        struct sem *c = &s->counters[index];
        switch (cmd) {
            case GETVAL: value = c->semval; break;
            case GETPID: value = c->sempid; break;
            case GETNCNT: value = c->semncnt; break;
            case GETZCNT: value = c->semzcnt; break;
            case SETVAL:
                if (arg.val < 0 || arg.val > MAX_VALUE) err = ERANGE;
                else {
                    c->semval = (unsigned short)arg.val;
                    c->sempid = getpid();
                    s->info.sem_ctime = time(NULL);
                    pthread_cond_broadcast(&changed);
                }
                break;
            default: err = EINVAL;
        }
    }
    pthread_mutex_unlock(&lock);
    return result("semctl", cmd, value, err);
}

typedef struct { LocalSet *set; int id; unsigned short *count; } Wait;

static void cancelled(void *context) {
    Wait *w = context;
    if (w->set->id == w->id) --*w->count;
    pthread_mutex_unlock(&lock);
}

static int apply(LocalSet *s, struct sembuf *ops, size_t count) {
    if (!s) return EINVAL;
    for (size_t i = 0; i < count; i++) {
        if (ops[i].sem_num >= s->info.sem_nsems) return EFBIG;
        // SEM_UNDO has no observable effect: all sets die with this process.
        if (ops[i].sem_flg & ~(SEM_UNDO | IPC_NOWAIT)) return EINVAL;
        if (!(s->info.sem_perm.mode & (ops[i].sem_op ? SEM_A : SEM_R))) return EACCES;
    }
    for (;;) {
        unsigned short pending[COUNTERS];
        for (int i = 0; i < s->info.sem_nsems; i++) pending[i] = s->counters[i].semval;
        size_t i;
        for (i = 0; i < count; i++) {
            unsigned k = ops[i].sem_num;
            int delta = ops[i].sem_op, next = pending[k] + delta;
            if (next < 0 || (!delta && next)) break;
            if (next > MAX_VALUE) return ERANGE;
            pending[k] = (unsigned short)next;
        }
        if (i == count) {
            // Commit the complete vector under the lock, including repeated indices.
            for (i = 0; i < count; i++) {
                unsigned k = ops[i].sem_num;
                s->counters[k].semval = pending[k];
                s->counters[k].sempid = getpid();
            }
            s->info.sem_otime = time(NULL);
            pthread_cond_broadcast(&changed);
            return 0;
        }
        if (ops[i].sem_flg & IPC_NOWAIT) return EAGAIN;
        struct sem *c = &s->counters[ops[i].sem_num];
        Wait waiter = {s, s->id, ops[i].sem_op ? &c->semncnt : &c->semzcnt};
        if (*waiter.count == USHRT_MAX) return ENOSPC;
        ++*waiter.count;
        int err;
        pthread_cleanup_push(cancelled, &waiter);
        err = pthread_cond_wait(&changed, &lock);
        pthread_cleanup_pop(0);
        if (s->id != waiter.id) return EIDRM;
        --*waiter.count;
        if (err) return err;
    }
}

EXPORT int semop(int id, struct sembuf *ops, size_t count) {
    if (!count || count > OPERATIONS || !ops)
        return result("semop", 0, 0, !count ? EINVAL : count > OPERATIONS ? E2BIG : EFAULT);
    struct sembuf copy[OPERATIONS];
    memcpy(copy, ops, count * sizeof *ops);
    pthread_mutex_lock(&lock);
    int err = apply(lookup(id), copy, count);
    pthread_mutex_unlock(&lock);
    return result("semop", 0, 0, err);
}
