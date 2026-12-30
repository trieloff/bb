export type Known = Record<string, unknown>;

function isRecord(value: unknown): value is Known {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export function parsed(text: string): unknown {
  const plain = text.trim();
  if (!/^[[{]/u.test(plain)) return undefined;
  try {
    return JSON.parse(plain) as unknown;
  } catch {
    return undefined;
  }
}

function inside(value: unknown): Known[] {
  if (Array.isArray(value)) return value.flatMap(inside);
  if (!isRecord(value)) return [];
  const { steps: _steps, ...rest } = value;
  const lists = Object.values(rest).filter(Array.isArray);
  return [value, ...lists.flatMap(inside)];
}

export function records(output: string): Known[] {
  const whole = inside(parsed(output));
  return whole.length > 0
    ? whole
    : output.split("\n").flatMap((line) => inside(parsed(line)));
}
