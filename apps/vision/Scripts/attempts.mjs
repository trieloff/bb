const MINUTE = 60 * 1000;
const PATIENCE = process.env.CI ? 3 : 1;
export const TIMES = {
  start: 8 * PATIENCE * MINUTE,
  startWithoutPermission: 3 * MINUTE,
  silence: 3 * PATIENCE * MINUTE,
  stop: MINUTE,
  tests: 30 * PATIENCE * MINUTE,
};

export function overdue({ began, firstTest, latest, isPermitted }, now) {
  if (firstTest) {
    if (now - latest > TIMES.silence) return "silence";
    return now - firstTest > TIMES.tests ? "tests" : null;
  }
  const limit = isPermitted ? TIMES.start : TIMES.startWithoutPermission;
  return now - began > limit ? "start" : null;
}

export async function twiceIfNeeded(attempt, { mayRetry = () => true, tell }) {
  let problem;
  try {
    const outcome = await attempt("");
    if (outcome.hasStarted || outcome.hasFinished || !mayRetry())
      return outcome;
    problem = "No test started";
  } catch (error) {
    if (!mayRetry(error)) throw error;
    problem = error.message.split("\n")[0];
  }
  tell(`  ${problem}. Trying once more.`);
  return attempt("-again");
}
