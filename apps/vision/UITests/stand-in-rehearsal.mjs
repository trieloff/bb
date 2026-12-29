const PATIENCE = process.env.CI ? 60_000 : 15_000;
const KEPT = ["bb.largeTouchTargets"];

const RUN = "stand-in-run";
let run = 0;

export const forgetting = () => `<script>
  if (localStorage.getItem("${RUN}") !== "${run}") {
    for (const key of Object.keys(localStorage))
      if (!${JSON.stringify(KEPT)}.includes(key)) localStorage.removeItem(key);
    localStorage.setItem("${RUN}", "${run}");
  }
</script>`;

let waitingApp = null;
let order = null;
let settle = null;

function handOver() {
  if (!waitingApp || !order) return;
  waitingApp.writeHead(200, { "content-type": "application/json" });
  waitingApp.end(JSON.stringify(order));
  waitingApp = null;
  order = null;
}

export function awaitOrder(response) {
  waitingApp = response;
  response.on("close", () => {
    if (waitingApp === response) waitingApp = null;
  });
  handOver();
}

export function startOver(next) {
  settle?.(false);
  run += 1;
  order = next;
  return new Promise((resolve) => {
    const timer = setTimeout(() => {
      order = null;
      resolve(false);
    }, PATIENCE);
    settle = (hasBegun) => {
      clearTimeout(timer);
      settle = null;
      resolve(hasBegun);
    };
    handOver();
  });
}

export const reportBegun = () => settle?.(true);
