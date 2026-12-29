// The engine is QuickJS-NG's own release in one file, as it is; README.md says which. It's
// included here for its few ways to the system to lead through this file.

#include "script.h"

#include <malloc/malloc.h>
#include <pthread.h>
#include <setjmp.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

struct BBScript {
    malloc_zone_t *zone;
    uint16_t *result;
    size_t resultUnits;
    /// When it has to stop, in nanoseconds.
    _Atomic uint64_t deadline;

    pthread_mutex_t lock;
    pthread_t thread;
    bool isRunning;

    // What follows is only for its own thread and the signal there.
    sigjmp_buf exit;
    volatile sig_atomic_t canExit;
    /// Something else in the app may wait for what it's in.
    volatile sig_atomic_t isBusy;
    volatile sig_atomic_t hasToExit;
};

static pthread_key_t current;
static pthread_once_t once = PTHREAD_ONCE_INIT;

static void leave(BBScript *script) {
    script->canExit = 0;
    siglongjmp(script->exit, 1);
}

static void onSignal(int number) {
    (void)number;
    BBScript *script = pthread_getspecific(current);
    if (!script || !script->canExit) return;
    if (script->isBusy) script->hasToExit = 1;
    else leave(script);
}

/// SIGURG does nothing by itself, and debuggers let it pass.
static void prepare(void) {
    pthread_key_create(&current, NULL);
    struct sigaction action = {.sa_handler = onSignal, .sa_flags = SA_RESTART};
    sigemptyset(&action.sa_mask);
    sigaction(SIGURG, &action, NULL);
}

static BBScript *enter(void) {
    BBScript *script = pthread_getspecific(current);
    if (script) script->isBusy = 1;
    return script;
}

static void done(BBScript *script) {
    if (!script) return;
    script->isBusy = 0;
    if (script->hasToExit && script->canExit) leave(script);
}

// MARK: - The engine's ways to the system

/// The C library has a lock around the time zone.
static struct tm *guardedLocalTime(const time_t *time, struct tm *parts) {
    BBScript *script = enter();
    struct tm *result = localtime_r(time, parts);
    done(script);
    return result;
}

/// What would end the app ends the call.
_Noreturn static void endCall(void) {
    BBScript *script = pthread_getspecific(current);
    if (script && script->canExit) leave(script);
    abort();
}

#define localtime_r guardedLocalTime
#define abort endCall
#include "quickjs-amalgam.c"
#undef abort
#undef localtime_r
// The engine forbids itself these.
#undef malloc
#undef free
#undef realloc

// All it takes is in a zone of its own, which goes as a whole. So nothing has to be put away
// in order, and nothing is left when it's stopped in the middle.

static void *zoneCalloc(void *zone, size_t count, size_t size) {
    BBScript *script = enter();
    void *memory = malloc_zone_calloc(zone, count, size);
    done(script);
    return memory;
}

static void *zoneMalloc(void *zone, size_t size) {
    BBScript *script = enter();
    void *memory = malloc_zone_malloc(zone, size);
    done(script);
    return memory;
}

static void *zoneRealloc(void *zone, void *memory, size_t size) {
    BBScript *script = enter();
    void *moved = malloc_zone_realloc(zone, memory, size);
    done(script);
    return moved;
}

static void zoneFree(void *zone, void *memory) {
    if (!memory) return;
    BBScript *script = enter();
    malloc_zone_free(zone, memory);
    done(script);
}

static size_t zoneSize(const void *memory) {
    BBScript *script = enter();
    size_t size = malloc_size(memory);
    done(script);
    return size;
}

static const JSMallocFunctions memory = {zoneCalloc, zoneMalloc, zoneFree, zoneRealloc, zoneSize};

// MARK: - A call

static uint64_t now(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

static int shouldStop(JSContext *context, void *opaque) {
    (void)context;
    return now() >= atomic_load_explicit(&((BBScript *)opaque)->deadline, memory_order_relaxed);
}

/// The text is in the script's zone, and stays there.
static const uint16_t *call(
    BBScript *script, const char *program, const char *code, size_t codeBytes, const char *input,
    size_t inputBytes, BBScriptLimits limits, size_t *units) {
    JSRuntime *runtime = JS_NewRuntime2(&memory, script->zone);
    if (!runtime) return NULL;
    JS_SetMemoryLimit(runtime, limits.memoryBytes);
    JS_SetMaxStackSize(runtime, limits.stackBytes);
    JS_SetInterruptHandler(runtime, shouldStop, script);
    JSContext *context = JS_NewContext(runtime);
    if (!context) return NULL;
    JSValue function = JS_Eval(context, program, strlen(program), "run.js", JS_EVAL_TYPE_GLOBAL);
    if (JS_IsException(function)) return NULL;
    JSValue texts[] = {
        JS_NewStringLen(context, code, codeBytes),
        JS_NewStringLen(context, input, inputBytes),
    };
    if (JS_IsException(texts[0]) || JS_IsException(texts[1])) return NULL;
    JSValue result = JS_Call(context, function, JS_UNDEFINED, 2, (JSValueConst *)texts);
    if (!JS_IsString(result)) return NULL;
    const uint16_t *text = JS_ToCStringLenUTF16(context, units, result);
    return *units <= limits.resultUnits ? text : NULL;
}

BBScript *BBScriptCreate(void) {
    pthread_once(&once, prepare);
    BBScript *script = calloc(1, sizeof(BBScript));
    if (!script) abort();
    pthread_mutex_init(&script->lock, NULL);
    atomic_init(&script->deadline, UINT64_MAX);
    return script;
}

void BBScriptFree(BBScript *script) {
    pthread_mutex_destroy(&script->lock);
    free(script->result);
    free(script);
}

static void setRunning(BBScript *script, bool isRunning) {
    pthread_mutex_lock(&script->lock);
    script->thread = pthread_self();
    script->isRunning = isRunning;
    pthread_mutex_unlock(&script->lock);
}

BBScriptEnd BBScriptRun(
    BBScript *script, const char *program, const char *code, size_t codeBytes, const char *input,
    size_t inputBytes, BBScriptLimits limits) {
    script->zone = malloc_create_zone(0, 0);
    if (!script->zone) return BBScriptFailed;
    pthread_setspecific(current, script);
    // Threads begun from one of the system's pool let none through.
    sigset_t signals;
    sigemptyset(&signals);
    sigaddset(&signals, SIGURG);
    pthread_sigmask(SIG_UNBLOCK, &signals, NULL);
    setRunning(script, true);
    if (sigsetjmp(script->exit, 1) == 0) {
        script->canExit = 1;
        size_t units = 0;
        const uint16_t *text = call(script, program, code, codeBytes, input, inputBytes, limits, &units);
        script->canExit = 0;
        uint16_t *copy = text ? malloc(units * sizeof(uint16_t) + 1) : NULL;
        if (copy) {
            memcpy(copy, text, units * sizeof(uint16_t));
            script->result = copy;
            script->resultUnits = units;
        }
    }
    // From here on there's no signal for this thread any more.
    setRunning(script, false);
    pthread_setspecific(current, NULL);
    malloc_destroy_zone(script->zone);
    script->zone = NULL;
    return script->result ? BBScriptReturned : BBScriptFailed;
}

const uint16_t *BBScriptResult(const BBScript *script, size_t *units) {
    *units = script->resultUnits;
    return script->result;
}

void BBScriptStopIn(BBScript *script, double seconds) {
    uint64_t deadline = now() + (uint64_t)(seconds * 1e9);
    uint64_t known = atomic_load(&script->deadline);
    while (deadline < known && !atomic_compare_exchange_weak(&script->deadline, &known, deadline)) {}
}

void BBScriptEndNow(BBScript *script) {
    pthread_mutex_lock(&script->lock);
    if (script->isRunning) pthread_kill(script->thread, SIGURG);
    pthread_mutex_unlock(&script->lock);
}
