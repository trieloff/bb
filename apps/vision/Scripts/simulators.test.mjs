import assert from "node:assert/strict";
import { test } from "node:test";
import { chooseSimulator, newestSystemFor } from "./simulators.mjs";

const system = (name) => `com.apple.CoreSimulator.SimRuntime.${name}`;
const runtime = (name, models, isAvailable = true) => ({
  ...{ identifier: system(name), isAvailable },
  supportedDeviceTypes: models.map((model) => ({ name: model })),
});
const [OLD, NEW] = [system("xrOS-26-5"), system("xrOS-27-2")];

test("takes the newest system there is for a model", () => {
  const runtimes = [
    runtime("iOS-27-10", ["iPhone 18 Pro"]),
    runtime("iOS-27-1", ["iPhone Duo"]),
    runtime("iOS-27-2", ["iPhone 18 Pro"]),
    runtime("xrOS-26-5", ["Apple Vision Pro"]),
    runtime("xrOS-27-2", ["Apple Vision Pro"]),
    runtime("xrOS-28-0", ["Apple Vision Pro"], false),
  ];
  const newest = (model) => newestSystemFor(model, runtimes);
  assert.equal(newest("iPhone 18 Pro"), system("iOS-27-10"));
  assert.equal(newest("iPhone Duo"), system("iOS-27-1"));
  assert.equal(newest("Apple Vision Pro"), NEW);
  assert.throws(() => newest("iPod"), /for iPod/u);
});

test("replaces only its own device on an older system", () => {
  const name = "Apple Vision Pro [bb Vision tests]";
  const device = (udid, more) => ({
    ...{ udid, name, system: OLD, state: "Shutdown", isAvailable: true },
    ...more,
  });
  const choose = (...devices) => {
    const { known, outdated } = chooseSimulator(name, NEW, devices);
    return [known?.udid ?? null, outdated.map(({ udid }) => udid)];
  };
  assert.deepEqual(choose(device("old")), [null, ["old"]]);
  const gone = device("gone", { isAvailable: false });
  const current = device("new", { system: NEW });
  assert.deepEqual(choose(gone, current), ["new", ["gone"]]);
  const others = [
    device("mine", { name: "Apple Vision Pro" }),
    device("busy", { state: "Booted" }),
    device("later", { system: system("xrOS-28-0"), isAvailable: false }),
  ];
  assert.deepEqual(choose(...others), [null, []]);
});
