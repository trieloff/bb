// One call of a function that an agent wrote, in a QuickJS of its own.

#ifndef BB_SCRIPT_H
#define BB_SCRIPT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#pragma clang assume_nonnull begin

typedef struct BBScript BBScript;

typedef struct {
    size_t memoryBytes;
    /// The thread it runs on needs about twice as much.
    size_t stackBytes;
    /// In UTF-16 units, as JavaScript counts.
    size_t resultUnits;
} BBScriptLimits;

typedef enum {
    BBScriptReturned,
    /// It threw, went beyond a limit, or was stopped.
    BBScriptFailed,
} BBScriptEnd;

BBScript *BBScriptCreate(void);
void BBScriptFree(BBScript *script);

/// Evaluates `program`, a function, and calls it with the two texts. All are UTF-8. Blocks
/// this thread until the end. For each script only once.
BBScriptEnd BBScriptRun(
    BBScript *script, const char *program, const char *code, size_t codeBytes, const char *input,
    size_t inputBytes, BBScriptLimits limits);

/// What came back, for as long as the script is there.
const uint16_t *_Nullable BBScriptResult(const BBScript *script, size_t *units);

/// From any thread: it stops itself so many seconds from now, unless that's sooner already.
void BBScriptStopIn(BBScript *script, double seconds);

/// From any thread: takes the thread out of it, wherever it is. The engine asks whether to
/// stop only between the steps of a program, and one step can be without end.
void BBScriptEndNow(BBScript *script);

#pragma clang assume_nonnull end

#endif
