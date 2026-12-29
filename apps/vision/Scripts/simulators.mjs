const versionOf = (system) =>
  (/\.\w+?-([\d-]+)$/u.exec(system)?.[1] ?? "").split("-").map(Number);

export function compareSystems(one, other) {
  const [a, b] = [one, other].map(versionOf);
  for (let index = 0; index < Math.max(a.length, b.length); index += 1) {
    const difference = (a[index] ?? 0) - (b[index] ?? 0);
    if (difference !== 0) return difference;
  }
  return 0;
}

export function newestSystemFor(model, runtimes) {
  const [newest] = runtimes
    .filter(({ isAvailable }) => isAvailable)
    .filter(({ supportedDeviceTypes }) =>
      supportedDeviceTypes.some(({ name }) => name === model),
    )
    .map(({ identifier }) => identifier)
    .sort((a, b) => compareSystems(b, a));
  if (!newest) throw new Error(`No system installed here is for ${model}.`);
  return newest;
}

export function chooseSimulator(name, system, devices) {
  const own = devices.filter((device) => device.name === name);
  return {
    known: own.find((one) => one.isAvailable && one.system === system) ?? null,
    outdated: own.filter(
      (one) =>
        one.state === "Shutdown" && compareSystems(one.system, system) < 0,
    ),
  };
}
