const MINUTE = 60 * 1000;
export const TIMES = {
  start: 8 * MINUTE,
  startWithoutPermission: 3 * MINUTE,
  silence: 3 * MINUTE,
  tests: 30 * MINUTE,
};

export function isOverdue({ began, firstTest, latest, isPermitted }, now) {
  if (firstTest)
    return now - latest > TIMES.silence || now - firstTest > TIMES.tests;
  return (
    now - began > (isPermitted ? TIMES.start : TIMES.startWithoutPermission)
  );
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
