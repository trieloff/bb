let failures = [];

export function setFailures(next = []) {
  failures = next.map(({ path, status, times, isForPage }) => ({
    path: new RegExp(path),
    status: status ?? 0,
    left: times ?? Infinity,
    isForPage: isForPage === true,
  }));
}

export const addFailure = (next) => {
  const before = failures;
  setFailures([next]);
  failures.push(...before);
};

export function fails(request, response, isApp) {
  const failure = failures.find(
    ({ path, left, isForPage }) =>
      left > 0 && isForPage !== isApp && path.test(request.url),
  );
  if (!failure) return false;
  failure.left -= 1;
  if (failure.status === 0) {
    request.socket.destroy();
    return true;
  }
  response.writeHead(failure.status, { "content-type": "application/json" });
  response.end(JSON.stringify({ code: "failed", message: "It was told to." }));
  return true;
}
