#!/usr/bin/env node
const PARTS = 6;
const LARGE = {
  phone: { title: "iPhone", build: "phone" },
  duo: { title: "iPhone Duo", build: "phone" },
  pad: { title: "iPad", build: "phone" },
};
const SMALL = {
  watch: { title: "Apple Watch", build: "watch" },
  ultra: { title: "Apple Watch Ultra", build: "watch" },
};

export function devicesFor(wish = "phone") {
  const all = Object.keys({ ...LARGE, ...SMALL });
  if (wish === "all") return all;
  if (!all.includes(wish)) throw new Error(`There's no device ${wish}.`);
  return [wish];
}

export function planFor(devices) {
  const tests = devices.flatMap((device) => {
    if (device in SMALL)
      return [{ ...SMALL[device], name: SMALL[device].title, tests: device }];
    const { title, build } = LARGE[device];
    return Array.from({ length: PARTS }, (_, index) => {
      const part = `${index + 1}/${PARTS}`;
      const tests = `${device} --part ${part}`;
      return { name: `${title} ${part}`, build, tests };
    });
  });
  return {
    builds: [...new Set(tests.map(({ build }) => build))],
    tests: tests.map(({ name, build, tests }) => ({
      ...{ name, build, tests },
      log: tests.replace(/ --part (\d+).*$/u, "-$1"),
    })),
  };
}

if (import.meta.main) {
  const plan = planFor(devicesFor(process.argv[2] || undefined));
  for (const [name, value] of Object.entries(plan))
    console.log(`${name}=${JSON.stringify(value)}`);
}
