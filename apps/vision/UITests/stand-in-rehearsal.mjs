const PATIENCE = 15_000;
const KEPT = ["bb.largeTouchTargets"];

export const forgetfulPage = `<script>
  for (const key of Object.keys(localStorage))
    if (!${JSON.stringify(KEPT)}.includes(key)) localStorage.removeItem(key);
</script>`;

let waitingApp = null;
let order = null;
let settle = null;
let isPageOld = false;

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
  isPageOld = true;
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

export function takeOldPage() {
  const wasOld = isPageOld;
  isPageOld = false;
  return wasOld;
}
