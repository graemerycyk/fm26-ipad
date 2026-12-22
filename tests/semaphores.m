// xcrun --sdk macosx clang -arch arm64 -fobjc-arc -Wall -Wextra -Werror tests/semaphores.m -o /tmp/test-semaphores
// Build as one translation unit so the tests cannot accidentally call the host's SysV APIs.
#include "../shim/overrides/libSystem_Semaphores.m"
#include <assert.h>

#define CHECK_ERROR(call, code) do { errno = 0; assert((call) == -1 && errno == (code)); } while (0)

typedef struct { int set; short delta; int ret, error; } Worker;

static void *waiter(void *context) {
    Worker *w = context;
    struct sembuf op = {0, w->delta, 0};
    w->ret = semop(w->set, &op, 1);
    w->error = errno;
    return NULL;
}

static pthread_t start_wait(Worker *w) {
    pthread_t thread;
    assert(!pthread_create(&thread, NULL, waiter, w));
    int query = w->delta ? GETNCNT : GETZCNT;
    for (int i = 0; i < 2000; i++) {
        if (semctl(w->set, 0, query) == 1) return thread;
        usleep(1000);
    }
    assert(0 && "worker failed to enter wait");
}

int main(void) {
    alarm(10);
    CHECK_ERROR(semget(42, 0, 0), ENOENT);
    int set = semget(42, 2, IPC_CREAT | IPC_EXCL | 0600);
    assert(set > 0 && semget(42, 0, 0600) == set);
    CHECK_ERROR(semget(42, 2, IPC_CREAT | IPC_EXCL | 0600), EEXIST);
    CHECK_ERROR(semget(42, 3, 0600), EINVAL);
    int first = semget(IPC_PRIVATE, 1, 0400);
    int other = semget(IPC_PRIVATE, 1, 0600);
    assert(first > 0 && other > 0 && first != other);
    CHECK_ERROR(semctl(first, 0, SETVAL, (union semun){.val = 1}), EACCES);
    assert(!semctl(first, 0, IPC_RMID) && !semctl(other, 0, IPC_RMID));

    struct semid_ds info;
    assert(!semctl(set, 0, IPC_STAT, (union semun){.buf = &info}));
    assert(info.sem_nsems == 2);
    CHECK_ERROR(semctl(set, 0, IPC_SET, (union semun){.buf = &info}), ENOTSUP);
    CHECK_ERROR(semctl(set, 0, 99), EINVAL);
    CHECK_ERROR(semctl(set, 2, GETVAL), EINVAL);
    CHECK_ERROR(semctl(set, 0, SETVAL, (union semun){.val = -1}), ERANGE);
    assert(!semctl(set, 0, SETVAL, (union semun){.val = 2}));
    assert(semctl(set, 0, GETVAL) == 2);
    unsigned short values[] = {5, 65535};
    union semun array = {.array = values};
    CHECK_ERROR(semctl(set, 0, SETALL, array), ERANGE);
    assert(!semctl(set, 0, GETALL, array) && values[0] == 2 && !values[1]);
    values[0] = 32767;
    assert(!semctl(set, 0, SETALL, array));
    struct sembuf ops[] = {{0, 1, SEM_UNDO}, {1, -1, IPC_NOWAIT}};
    CHECK_ERROR(semop(set, ops, 1), ERANGE);
    ops[0].sem_op = -1;
    CHECK_ERROR(semop(set, ops, 2), EAGAIN);
    assert(semctl(set, 0, GETVAL) == 32767);
    ops[1].sem_num = 0;
    assert(!semop(set, ops, 2) && semctl(set, 0, GETVAL) == 32765);
    ops[1].sem_num = 2;
    CHECK_ERROR(semop(set, ops, 2), EFBIG);
    CHECK_ERROR(semop(set, ops, 129), E2BIG);
    CHECK_ERROR(semop(set, NULL, 1), EFAULT);

    Worker w = {.set = set, .delta = 0};
    pthread_t thread = start_wait(&w);
    assert(!semctl(set, 0, SETVAL, (union semun){.val = 0}));
    assert(!pthread_join(thread, NULL) && !w.ret && !semctl(set, 0, GETZCNT));
    w.delta = -1;
    thread = start_wait(&w);
    ops[0].sem_op = 1;
    assert(!semop(set, ops, 1));
    assert(!pthread_join(thread, NULL) && !w.ret && !semctl(set, 0, GETVAL));
    thread = start_wait(&w);
    assert(!semctl(set, 0, IPC_RMID));
    int replacement = semget(42, 1, IPC_CREAT | 0600);
    assert(replacement > 0 && replacement != set);
    assert(!pthread_join(thread, NULL) && w.ret == -1 && w.error == EIDRM);
    CHECK_ERROR(semctl(set, 0, GETVAL), EINVAL);
    assert(!semctl(replacement, 0, GETNCNT) && !semctl(replacement, 0, IPC_RMID));
    puts("Local semaphore tests passed.");
    return 0;
}
