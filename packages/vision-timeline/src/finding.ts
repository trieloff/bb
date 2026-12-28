export const EXACT = 0;
export const BEGINS = 1;
const WORD = 2;
export const WORDS = 3;
export const MIDDLE = 4;
export const LETTERS = 5;
export const MISTAKE = 6;

const NO_START = 0;
const HUMP = 1;
const NEW_WORD = 2;

const LEAST_WITH_GAPS = 3;
const LEAST_FORGIVEN = 4;
const LEAST_JOINED = 5;
const LEAST_UNFINISHED = 6;
const LEAST_JOINED_FORGIVEN = 8;

const DIGITS = 1 << 26;
const OTHERS = 1 << 27;

type Span = readonly [from: number, to: number];

export interface Text {
  letters: string;
  spaced: string;
  places: number[];
  ends: number[];
  starts: number[];
  words: number[];
  beginnings: number[];
  kinds: number;
}

export interface Query {
  raw: string;
  whole: Text;
  terms: Text[];
}

export interface Hit {
  tier: number;
  spans: readonly Span[];
}

const ACCENTS = /\p{M}+/gu;
const ACCENT = /\p{M}/u;
const LETTER = /[\p{L}\p{N}]/u;
const DIGIT = /\p{N}/u;
const CAPITAL = /\p{Lu}/u;
const SMALL = /\p{Ll}/u;
const APOSTROPHE = /['’]/u;
const VOWEL = /[aeiou]/u;

function kindOf(code: number): number {
  if (code >= 97 && code <= 122) return 1 << (code - 97);
  return code >= 48 && code <= 57 ? DIGITS : OTHERS;
}

function fold(letter: string): string {
  if (letter === "ß") return "ss";
  return letter.normalize("NFKD").replace(ACCENTS, "").toLowerCase();
}

function startOf(before: string, letter: string, after: string): number {
  if (!LETTER.test(before)) return NEW_WORD;
  if (DIGIT.test(letter)) return DIGIT.test(before) ? NO_START : HUMP;
  if (!CAPITAL.test(letter)) return NO_START;
  return SMALL.test(before) || (CAPITAL.test(before) && SMALL.test(after))
    ? HUMP
    : NO_START;
}

export function readText(text: string): Text {
  const read: Text = {
    letters: "",
    spaced: "",
    places: [],
    ends: [],
    starts: [],
    words: [],
    beginnings: [],
    kinds: 0,
  };
  const signs = [...text];
  let place = 0;
  let before = " ";
  for (const [index, sign] of signs.entries()) {
    const end = place + sign.length;
    if (LETTER.test(sign)) {
      const start = startOf(before, sign, signs[index + 1] ?? "");
      const letters = fold(sign);
      if (start === NEW_WORD && read.spaced !== "") read.spaced += " ";
      if (start !== NO_START) read.beginnings.push(read.letters.length);
      for (let unit = 0; unit < letters.length; unit += 1) {
        read.places.push(place);
        read.ends.push(end);
        read.starts.push(unit === 0 ? start : NO_START);
        read.words.push(read.beginnings.length - 1);
        read.kinds |= kindOf(letters.charCodeAt(unit));
      }
      read.letters += letters;
      read.spaced += letters;
      before = sign;
    } else if (!ACCENT.test(sign) && !isInside(sign, before)) {
      before = sign;
    }
    place = end;
  }
  return read;
}

function isInside(sign: string, before: string): boolean {
  return APOSTROPHE.test(sign) && LETTER.test(before);
}

export function readQuery(query: string): Query {
  const whole = readText(query);
  return {
    raw: query.trim().toLowerCase(),
    whole,
    terms: whole.spaced
      .split(" ")
      .filter((term) => term !== "")
      .map(readText),
  };
}

function crosses(text: Text, from: number, to: number): boolean {
  for (let index = from + 1; index < to; index += 1) {
    if (text.starts[index] === NEW_WORD) return true;
  }
  return false;
}

function inOnePiece(term: string, text: Text): Hit | null {
  let best: Hit | null = null;
  let from = text.letters.indexOf(term);
  const isLong = term.length >= LEAST_JOINED || term === text.letters;
  if (from === 0 && (isLong || !crosses(text, 0, term.length))) {
    return {
      tier: term.length === text.letters.length ? EXACT : BEGINS,
      spans: [[0, term.length]],
    };
  }
  while (from !== -1) {
    const to = from + term.length;
    const isJoined = crosses(text, from, to);
    const tier =
      text.starts[from] === NO_START ? MIDDLE : isJoined ? WORDS : WORD;
    if ((tier !== MIDDLE || !isJoined) && (best === null || tier < best.tier)) {
      best = { tier, spans: [[from, to]] };
      if (tier === WORD) return best;
    }
    from = text.letters.indexOf(term, from + 1);
  }
  return best;
}

function isSubsequence(term: string, letters: string): boolean {
  let from = -1;
  for (let index = 0; index < term.length; index += 1) {
    from = letters.indexOf(term.charAt(index), from + 1);
    if (from === -1) return false;
  }
  return true;
}

function spansOf(places: readonly number[]): Span[] {
  const spans: [number, number][] = [];
  for (const place of places) {
    const last = spans.at(-1);
    if (last !== undefined && last[1] === place) last[1] = place + 1;
    else spans.push([place, place + 1]);
  }
  return spans;
}

function follow(
  term: string,
  text: Text,
  next: number,
  place: number,
  ahead: (place: number) => readonly number[],
  dead: Set<number>,
): number[] | null {
  if (next === term.length) return [place];
  const key = next * text.letters.length + place;
  if (dead.has(key)) return null;
  for (const candidate of [place + 1, ...ahead(place)]) {
    if (text.letters[candidate] !== term[next]) continue;
    const rest = follow(term, text, next + 1, candidate, ahead, dead);
    if (rest !== null) return [place, ...rest];
  }
  dead.add(key);
  return null;
}

function fromStarts(term: string, text: Text): Span[] | null {
  const { letters, words, beginnings } = text;
  const isWord = VOWEL.test(term) && term.length >= LEAST_FORGIVEN;
  const wordStarts = (place: number) =>
    (isWord ? [1] : [1, 2]).flatMap(
      (skip) => beginnings[(words[place] ?? 0) + skip] ?? [],
    );
  const sameWord = (place: number) =>
    [2, 3, 4]
      .map((step) => place + step)
      .filter((candidate) => words[candidate] === words[place]);
  const ways =
    term.length < LEAST_WITH_GAPS ? [wordStarts] : [wordStarts, sameWord];
  const most = isWord && term.length < LEAST_UNFINISHED ? 2 : 3;
  for (const ahead of ways) {
    const dead = new Set<number>();
    for (const start of beginnings) {
      if (letters[start] !== term[0]) continue;
      const places = follow(term, text, 1, start, ahead, dead);
      if (places === null) continue;
      const spans = spansOf(places);
      if (!isWord || spans.length <= most) return spans;
    }
  }
  return null;
}

function withOneGap(term: string, text: Text): Span[] | null {
  if (term.length < LEAST_FORGIVEN) return null;
  const { letters, words } = text;
  for (let size = term.length - 1; size > 0; size -= 1) {
    const head = term.slice(0, size);
    const tail = term.slice(size);
    let from = letters.indexOf(head);
    while (from !== -1) {
      const next = from + size + 1;
      if (
        words[from] === words[next + tail.length - 1] &&
        letters.startsWith(tail, next)
      ) {
        return [
          [from, from + size],
          [next, next + tail.length],
        ];
      }
      from = letters.indexOf(head, from + 1);
    }
  }
  return null;
}

function inOrder(term: string, text: Text): Hit | null {
  if (term.length < 2 || !isSubsequence(term, text.letters)) return null;
  const spans = fromStarts(term, text) ?? withOneGap(term, text);
  return spans === null ? null : { tier: LETTERS, spans };
}

function slip(term: string, text: Text, start: number): number[] | null {
  const { letters, starts } = text;
  let size = 0;
  while (size < term.length && term[size] === letters[start + size]) size += 1;
  const place = start + size;
  const endsAt = (index: number) =>
    index >= letters.length || starts[index] !== NO_START;
  const isLast = size === term.length - 1;
  const goOn = (next: number, from: number) => {
    const end = from + term.length - next;
    const isWhole =
      term.length >= LEAST_UNFINISHED || endsAt(end) || endsAt(end + 1);
    return isWhole && letters.startsWith(term.slice(next), from)
      ? [start, place, from, end]
      : null;
  };
  if (
    !isLast &&
    term[size] === letters[place + 1] &&
    term[size + 1] === letters[place]
  ) {
    const swapped = goOn(size + 2, place + 2);
    if (swapped !== null) return [start, swapped[3] ?? place];
  }
  if (size === 0) return null;
  return (
    goOn(size, place + 1) ??
    (!isLast || endsAt(place + 1) ? goOn(size + 1, place + 1) : null) ??
    (!isLast || endsAt(place) ? goOn(size + 1, place) : null)
  );
}

function withMistake(term: Text, text: Text): Hit | null {
  const { letters, kinds } = term;
  const missing = kinds & ~text.kinds;
  const isForgiven =
    letters.length >= LEAST_FORGIVEN &&
    (kinds & DIGITS) === 0 &&
    (missing & (missing - 1)) === 0;
  if (!isForgiven) return null;
  for (const start of text.beginnings) {
    const places = slip(letters, text, start);
    const end = places?.at(-1);
    if (places === null || end === undefined) continue;
    const isJoined = crosses(text, start, end);
    if (isJoined && letters.length < LEAST_JOINED_FORGIVEN) continue;
    const spans: Span[] = [];
    for (let index = 0; index < places.length; index += 2) {
      const from = places[index] ?? 0;
      const to = places[index + 1] ?? from;
      if (to > from) spans.push([from, to]);
    }
    return { tier: MISTAKE, spans };
  }
  return null;
}

function findTerm(term: Text, text: Text, forgives: boolean): Hit | null {
  if ((term.kinds & ~text.kinds) === 0) {
    const hit = inOnePiece(term.letters, text) ?? inOrder(term.letters, text);
    if (hit !== null) return hit;
  }
  return forgives ? withMistake(term, text) : null;
}

function findTerms(
  terms: readonly Text[],
  text: Text,
  beside: Text | undefined,
  forgives: boolean,
): Hit | null {
  let worst = WORDS;
  let isAbout = false;
  const spans: Span[] = [];
  for (const term of terms) {
    const isShort = term.letters.length < LEAST_WITH_GAPS;
    const isFit = (hit: Hit | null) =>
      hit !== null && (!isShort || hit.tier < MIDDLE) ? hit : null;
    const own = isFit(findTerm(term, text, forgives));
    const other =
      beside === undefined || (own !== null && own.tier <= WORDS)
        ? null
        : isFit(findTerm(term, beside, forgives));
    if (own !== null) isAbout = true;
    const best =
      own === null || (other !== null && other.tier < own.tier) ? other : own;
    if (best === null) return null;
    if (best === own) spans.push(...own.spans);
    worst = Math.max(worst, best.tier);
  }
  return isAbout ? { tier: worst, spans } : null;
}

export function find(
  { whole, terms }: Query,
  text: Text,
  beside: Text | undefined,
  forgives: boolean,
): Hit | null {
  const [first] = terms;
  if (first === undefined) return null;
  if (terms.length === 1) return findTerm(first, text, forgives);
  if ((whole.kinds & ~(text.kinds | (beside?.kinds ?? 0))) !== 0 && !forgives) {
    return null;
  }
  const hit =
    (whole.kinds & ~text.kinds) === 0 ? inOnePiece(whole.letters, text) : null;
  if (hit !== null) return hit;
  if (text.spaced.includes(whole.spaced)) {
    const from = text.letters.indexOf(whole.letters);
    return { tier: MIDDLE, spans: [[from, from + whole.letters.length]] };
  }
  return findTerms(terms, text, beside, forgives);
}

export function marksOf(
  { places, ends }: Text,
  spans: readonly Span[],
): [number, number][] {
  const marks: [number, number][] = [];
  const sorted = [...spans].sort(([left], [right]) => left - right);
  for (const [from, to] of sorted) {
    const start = places[from];
    const end = ends[to - 1];
    if (start === undefined || end === undefined) continue;
    const last = marks.at(-1);
    if (last !== undefined && start <= last[1])
      last[1] = Math.max(last[1], end);
    else marks.push([start, end]);
  }
  return marks;
}
